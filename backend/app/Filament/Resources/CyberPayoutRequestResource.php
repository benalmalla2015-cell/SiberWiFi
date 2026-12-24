<?php

namespace App\Filament\Resources;

use App\Filament\Resources\CyberPayoutRequestResource\Pages;
use App\Models\CyberOwnerEarning;
use App\Models\CyberPayoutRequest;
use Filament\Forms;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Tables;
use Filament\Tables\Table;
use Illuminate\Support\Facades\DB;

class CyberPayoutRequestResource extends Resource
{
    protected static ?string $model = CyberPayoutRequest::class;
    protected static ?int $navigationSort = 3;

    public static function getNavigationIcon(): ?string { return 'heroicon-o-banknotes'; }
    public static function getNavigationLabel(): string { return 'طلبات سحب الملاك'; }
    public static function getNavigationGroup(): ?string { return 'سايبرنت'; }

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('معلومات الطلب')->schema([
                Forms\Components\Select::make('network_id')
                    ->label('الشبكة')
                    ->relationship('network', 'name')
                    ->disabled()
                    ->required(),
                Forms\Components\TextInput::make('amount')
                    ->label('المبلغ المطلوب')->numeric()->required()->suffix('ر.ي'),
                Forms\Components\Select::make('status')
                    ->label('الحالة')
                    ->options([
                        'pending' => 'قيد المراجعة',
                        'approved' => 'تمت الموافقة',
                        'paid' => 'تم الصرف',
                        'rejected' => 'مرفوض',
                    ])
                    ->required(),
                Forms\Components\TextInput::make('processed_at')
                    ->label('تاريخ المعالجة')
                    ->disabled()
                    ->formatStateUsing(fn ($state) => $state?->format('Y-m-d H:i'))
                    ->dehydrated(false),
            ])->columns(2),
            Section::make('ملاحظات')->schema([
                Forms\Components\Textarea::make('admin_note')->label('ملاحظة إدارية')->rows(3),
            ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->modifyQueryUsing(fn ($query) => $query->with(['network.owner']))
            ->columns([
                Tables\Columns\TextColumn::make('id')->label('#')->sortable(),
                Tables\Columns\TextColumn::make('network.name')->label('الشبكة')->searchable()->default('—'),
                Tables\Columns\TextColumn::make('network.owner.name')->label('المالك')->default('—'),
                Tables\Columns\TextColumn::make('amount')->label('المبلغ')->money('YER')->sortable(),
                Tables\Columns\BadgeColumn::make('status')
                    ->label('الحالة')
                    ->colors([
                        'warning' => 'pending',
                        'primary' => 'approved',
                        'success' => 'paid',
                        'danger' => 'rejected',
                    ])
                    ->formatStateUsing(fn ($state) => match ($state) {
                        'pending' => 'قيد المراجعة',
                        'approved' => 'تمت الموافقة',
                        'paid' => 'تم الصرف',
                        'rejected' => 'مرفوض',
                        default => $state,
                    }),
                Tables\Columns\TextColumn::make('admin_note')->label('ملاحظة')->limit(30)->default('—'),
                Tables\Columns\TextColumn::make('created_at')->label('تاريخ الطلب')->dateTime()->sortable(),
            ])
            ->filters([
                Tables\Filters\SelectFilter::make('status')->label('الحالة')->options([
                    'pending' => 'قيد المراجعة',
                    'approved' => 'تمت الموافقة',
                    'paid' => 'تم الصرف',
                    'rejected' => 'مرفوض',
                ]),
            ])
            ->actions([
                \Filament\Actions\EditAction::make()->label('معالجة'),
                \Filament\Actions\Action::make('approve')
                    ->label('موافقة')
                    ->icon('heroicon-o-check-circle')
                    ->color('primary')
                    ->requiresConfirmation()
                    ->action(function (CyberPayoutRequest $record) {
                        $record->update(['status' => CyberPayoutRequest::STATUS_APPROVED]);
                        self::notifyOwner($record, 'تمت الموافقة على طلب السحب',
                            'تمت الموافقة على طلب سحبك بمبلغ ' . number_format((float) $record->amount) . ' ريال.');
                    })
                    ->visible(fn (?CyberPayoutRequest $record) => $record?->status === CyberPayoutRequest::STATUS_PENDING),
                \Filament\Actions\Action::make('pay')
                    ->label('تسجيل الصرف')
                    ->icon('heroicon-o-banknotes')
                    ->color('success')
                    ->modalHeading('تسجيل صرف المستحقات')
                    ->modalDescription('سيتم تعليم أرباح الشبكة المستحقة كمدفوعة وربطها بهذا الطلب.')
                    ->modalSubmitActionLabel('تأكيد الصرف')
                    ->form([
                        Forms\Components\Textarea::make('admin_note')->label('ملاحظة إدارية')->rows(3),
                    ])
                    ->action(function (CyberPayoutRequest $record, array $data) {
                        DB::transaction(function () use ($record, $data) {
                            $record->update([
                                'status' => CyberPayoutRequest::STATUS_PAID,
                                'admin_note' => $data['admin_note'] ?? $record->admin_note,
                                'processed_by' => auth()->id(),
                                'processed_at' => now(),
                            ]);
                            $record->network?->earnings()
                                ->where('status', CyberOwnerEarning::STATUS_PAYABLE)
                                ->update([
                                    'status' => CyberOwnerEarning::STATUS_PAID,
                                    'payout_request_id' => $record->id,
                                ]);
                        });
                        self::notifyOwner($record, 'تم صرف مستحقاتك',
                            'تم صرف مبلغ ' . number_format((float) $record->amount) . ' ريال من أرباح شبكتك.');
                    })
                    ->visible(fn (?CyberPayoutRequest $record) => in_array(
                        $record?->status,
                        [CyberPayoutRequest::STATUS_PENDING, CyberPayoutRequest::STATUS_APPROVED],
                        true
                    )),
                \Filament\Actions\Action::make('reject')
                    ->label('رفض')
                    ->icon('heroicon-o-x-circle')
                    ->color('danger')
                    ->modalHeading('رفض طلب السحب')
                    ->modalSubmitActionLabel('تأكيد الرفض')
                    ->form([
                        Forms\Components\Textarea::make('admin_note')->label('سبب الرفض')->required()->rows(3),
                    ])
                    ->action(function (CyberPayoutRequest $record, array $data) {
                        $record->update([
                            'status' => CyberPayoutRequest::STATUS_REJECTED,
                            'admin_note' => $data['admin_note'],
                            'processed_by' => auth()->id(),
                            'processed_at' => now(),
                        ]);
                        self::notifyOwner($record, 'تم رفض طلب السحب',
                            'تم رفض طلب سحبك. السبب: ' . $data['admin_note']);
                    })
                    ->visible(fn (?CyberPayoutRequest $record) => in_array(
                        $record?->status,
                        [CyberPayoutRequest::STATUS_PENDING, CyberPayoutRequest::STATUS_APPROVED],
                        true
                    )),
            ])
            ->defaultSort('created_at', 'desc')
            ->paginated([25, 50, 100]);
    }

    private static function notifyOwner(CyberPayoutRequest $record, string $title, string $body): void
    {
        try {
            $owner = $record->network?->owner;
            if ($owner) {
                app(\App\Services\NotificationService::class)->send(
                    $owner, $title, $body,
                    ['type' => 'cyber_payout', 'payout_id' => $record->id]
                );
            }
        } catch (\Throwable $e) {
            \Log::warning('CyberPayout notification failed: ' . $e->getMessage());
        }
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListCyberPayoutRequests::route('/'),
            'edit' => Pages\EditCyberPayoutRequest::route('/{record}/edit'),
        ];
    }
}
