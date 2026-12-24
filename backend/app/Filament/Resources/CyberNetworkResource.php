<?php

namespace App\Filament\Resources;

use App\Filament\Resources\CyberNetworkResource\Pages;
use App\Models\CyberNetwork;
use App\Models\CyberOwnerEarning;
use App\Models\CyberUsageSession;
use Filament\Forms;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Tables;
use Filament\Tables\Table;
use Illuminate\Support\Facades\Crypt;

class CyberNetworkResource extends Resource
{
    protected static ?string $model = CyberNetwork::class;
    protected static ?int $navigationSort = 2;

    public static function getNavigationIcon(): ?string { return 'heroicon-o-signal'; }
    public static function getNavigationLabel(): string { return 'شبكات سايبرنت'; }
    public static function getNavigationGroup(): ?string { return 'سايبرنت'; }

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('بيانات الشبكة')->schema([
                Forms\Components\TextInput::make('name')
                    ->label('اسم الشبكة')->required()->maxLength(255),
                Forms\Components\Select::make('owner_user_id')
                    ->label('المالك')
                    ->relationship(
                        'owner', 'name',
                        fn ($query) => $query->where('type', 'network_owner')
                    )
                    ->searchable(['name', 'phone'])
                    ->preload()
                    ->required(),
                Forms\Components\TextInput::make('nas_identifier')
                    ->label('NAS-Identifier')->required()->maxLength(255)
                    ->unique(ignoreRecord: true)
                    ->helperText('معرّف ثابت يرسله الراوتر في طلبات RADIUS'),
                Forms\Components\TextInput::make('router_identity')
                    ->label('هوية الراوتر')->maxLength(255),
                Forms\Components\Select::make('status')
                    ->label('الحالة')
                    ->options([
                        'pending' => 'بانتظار الاعتماد',
                        'active' => 'معتمدة',
                        'suspended' => 'معلّقة',
                    ])
                    ->required()
                    ->default('pending'),
                Forms\Components\TextInput::make('commission_pct')
                    ->label('عمولة المنصة من هذه الشبكة')->numeric()->suffix('%')
                    ->default(10)->minValue(0)->maxValue(100),
            ])->columns(2),

            Section::make('وصول RouterOS API')->schema([
                Forms\Components\TextInput::make('api_host')
                    ->label('عنوان API')->maxLength(255),
                Forms\Components\TextInput::make('api_port')
                    ->label('منفذ API')->numeric()->default(8728),
                Forms\Components\TextInput::make('api_user')
                    ->label('مستخدم API')->maxLength(255),
                Forms\Components\TextInput::make('api_password_enc')
                    ->label('كلمة مرور API')->password()
                    ->formatStateUsing(fn () => null)
                    ->dehydrateStateUsing(fn ($state) => Crypt::encryptString($state))
                    ->dehydrated(fn ($state) => filled($state))
                    ->helperText('مشفّرة — اتركها فارغة للإبقاء على الحالية'),
            ])->columns(2),

            Section::make('RADIUS')->schema([
                Forms\Components\TextInput::make('radius_secret_hash')
                    ->label('سر RADIUS')->password()
                    ->formatStateUsing(fn () => null)
                    ->dehydrateStateUsing(fn ($state) => Crypt::encryptString($state))
                    ->dehydrated(fn ($state) => filled($state))
                    ->helperText('سر فريد لكل شبكة — مشفّر، اتركه فارغاً للإبقاء على الحالي'),
            ])->columns(1),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->modifyQueryUsing(fn ($query) => $query
                ->with('owner')
                ->addSelect([
                    'usage_bytes' => CyberUsageSession::selectRaw('COALESCE(SUM(bytes_in + bytes_out), 0)')
                        ->whereColumn('network_id', 'cyber_networks.id'),
                    'payable_amount' => CyberOwnerEarning::selectRaw('COALESCE(SUM(amount), 0)')
                        ->whereColumn('network_id', 'cyber_networks.id')
                        ->where('status', CyberOwnerEarning::STATUS_PAYABLE),
                ]))
            ->columns([
                Tables\Columns\TextColumn::make('name')->label('الشبكة')->searchable()->sortable(),
                Tables\Columns\TextColumn::make('owner.name')->label('المالك')->searchable()->default('—'),
                Tables\Columns\TextColumn::make('owner.phone')->label('هاتف المالك')->default('—'),
                Tables\Columns\TextColumn::make('nas_identifier')->label('NAS-ID')->searchable(),
                Tables\Columns\BadgeColumn::make('status')
                    ->label('الحالة')
                    ->colors([
                        'warning' => 'pending',
                        'success' => 'active',
                        'danger' => 'suspended',
                    ])
                    ->formatStateUsing(fn ($state) => match ($state) {
                        'pending' => 'بانتظار الاعتماد',
                        'active' => 'معتمدة',
                        'suspended' => 'معلّقة',
                        default => $state,
                    }),
                Tables\Columns\TextColumn::make('usage_bytes')
                    ->label('الاستهلاك الكلي')
                    ->formatStateUsing(fn ($state) => self::formatBytes((int) $state)),
                Tables\Columns\TextColumn::make('payable_amount')
                    ->label('مستحق للمالك')->money('YER'),
                Tables\Columns\TextColumn::make('commission_pct')->label('العمولة')->suffix('%'),
                Tables\Columns\TextColumn::make('radius_secret_hash')
                    ->label('سر RADIUS')
                    ->formatStateUsing(fn ($state) => filled($state) ? '••••••••' : '—'),
                Tables\Columns\TextColumn::make('created_at')->label('أضيفت')->date()->sortable(),
            ])
            ->filters([
                Tables\Filters\SelectFilter::make('status')->label('الحالة')->options([
                    'pending' => 'بانتظار الاعتماد',
                    'active' => 'معتمدة',
                    'suspended' => 'معلّقة',
                ]),
            ])
            ->actions([
                \Filament\Actions\EditAction::make()->label('تعديل'),
                \Filament\Actions\Action::make('approve')
                    ->label('اعتماد')
                    ->icon('heroicon-o-check-circle')
                    ->color('success')
                    ->requiresConfirmation()
                    ->action(function (CyberNetwork $record) {
                        $record->update(['status' => CyberNetwork::STATUS_ACTIVE]);
                        self::notifyOwner($record, 'تم اعتماد شبكتك',
                            "شبكة «{$record->name}» أصبحت جزءاً من تجوال سايبرنت.");
                    })
                    ->visible(fn (?CyberNetwork $record) => $record?->status !== CyberNetwork::STATUS_ACTIVE),
                \Filament\Actions\Action::make('suspend')
                    ->label('تعليق')
                    ->icon('heroicon-o-pause-circle')
                    ->color('danger')
                    ->requiresConfirmation()
                    ->modalDescription('تعليق الشبكة يوقف احتساب أرباح جديدة لها دون حذف سجلها.')
                    ->action(function (CyberNetwork $record) {
                        $record->update(['status' => CyberNetwork::STATUS_SUSPENDED]);
                        self::notifyOwner($record, 'تم تعليق شبكتك',
                            "شبكة «{$record->name}» علّقت مؤقتاً — راجع الإدارة.");
                    })
                    ->visible(fn (?CyberNetwork $record) => $record?->status === CyberNetwork::STATUS_ACTIVE),
                \Filament\Actions\DeleteAction::make()->label('حذف')
                    ->visible(fn (?CyberNetwork $record) => $record !== null
                        && ! $record->usageSessions()->exists()
                        && ! $record->earnings()->exists()),
            ])
            ->defaultSort('created_at', 'desc')
            ->paginated([25, 50]);
    }

    public static function formatBytes(int $bytes): string
    {
        if ($bytes >= 1024 ** 3) {
            return round($bytes / 1024 ** 3, 2) . ' GB';
        }
        if ($bytes >= 1024 ** 2) {
            return round($bytes / 1024 ** 2, 1) . ' MB';
        }

        return $bytes . ' B';
    }

    private static function notifyOwner(CyberNetwork $record, string $title, string $body): void
    {
        try {
            if ($record->owner) {
                app(\App\Services\NotificationService::class)->send(
                    $record->owner, $title, $body,
                    ['type' => 'cyber_network', 'network_id' => $record->id]
                );
            }
        } catch (\Throwable $e) {
            \Log::warning('CyberNetwork notification failed: ' . $e->getMessage());
        }
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListCyberNetworks::route('/'),
            'create' => Pages\CreateCyberNetwork::route('/create'),
            'edit' => Pages\EditCyberNetwork::route('/{record}/edit'),
        ];
    }
}
