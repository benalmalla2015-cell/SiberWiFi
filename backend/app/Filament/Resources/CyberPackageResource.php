<?php

namespace App\Filament\Resources;

use App\Filament\Resources\CyberPackageResource\Pages;
use App\Models\CyberPackage;
use Filament\Forms;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Schema;
use Filament\Tables;
use Filament\Tables\Table;

class CyberPackageResource extends Resource
{
    protected static ?string $model = CyberPackage::class;
    protected static ?int $navigationSort = 1;

    public static function getNavigationIcon(): ?string { return 'heroicon-o-gift'; }
    public static function getNavigationLabel(): string { return 'باقات سايبرنت'; }
    public static function getNavigationGroup(): ?string { return 'سايبرنت'; }

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Grid::make(2)->schema([
                Forms\Components\TextInput::make('name')
                    ->label('الاسم (إنجليزي)')->required()->maxLength(255),
                Forms\Components\TextInput::make('name_ar')
                    ->label('الاسم (عربي)')->maxLength(255),
            ]),
            Grid::make(3)->schema([
                Forms\Components\TextInput::make('price')
                    ->label('السعر (جنوب)')->numeric()->required()
                    ->minValue(0)->suffix('ر.ي'),
                Forms\Components\TextInput::make('data_value')
                    ->label('السعة')->numeric()->minValue(0)
                    ->dehydrated(false)
                    ->afterStateHydrated(fn ($component, $record) =>
                        $component->state(self::quotaParts($record?->data_limit_gb)['value']))
                    ->helperText('فارغ = بلا حد سعة'),
                Forms\Components\Select::make('data_unit')
                    ->label('وحدة السعة')
                    ->options(['MB' => 'ميجابايت', 'GB' => 'جيجابايت'])
                    ->dehydrated(false)
                    ->afterStateHydrated(fn ($component, $record) =>
                        $component->state(self::quotaParts($record?->data_limit_gb)['unit'])),
            ]),
            Grid::make(3)->schema([
                Forms\Components\TextInput::make('duration_value')
                    ->label('المدة')->numeric()->minValue(1)->required()
                    ->dehydrated(false)
                    ->afterStateHydrated(fn ($component, $record) =>
                        $component->state(self::durationParts($record)['value'])),
                Forms\Components\Select::make('duration_unit')
                    ->label('وحدة المدة')
                    ->options(['hours' => 'ساعات', 'days' => 'أيام'])
                    ->dehydrated(false)
                    ->afterStateHydrated(fn ($component, $record) =>
                        $component->state(self::durationParts($record)['unit'])),
                Forms\Components\TextInput::make('rate_limit')
                    ->label('حد السرعة (Rate-Limit)')
                    ->placeholder('مثال: 10M/10M')
                    ->helperText('Mikrotik-Rate-Limit — فارغ = الافتراضي'),
            ]),
            Grid::make(2)->schema([
                Forms\Components\TextInput::make('sort_order')
                    ->label('الترتيب')->numeric()->default(0),
                Forms\Components\Toggle::make('is_active')
                    ->label('مفعّلة')->default(true),
            ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->columns([
                Tables\Columns\TextColumn::make('name_ar')->label('الباقة')
                    ->formatStateUsing(fn ($state, $record) => $state ?: $record->name)
                    ->searchable(['name', 'name_ar'])->sortable(),
                Tables\Columns\TextColumn::make('price')->label('السعر')->money('YER')->sortable(),
                Tables\Columns\TextColumn::make('quota_label')->label('السعة'),
                Tables\Columns\TextColumn::make('duration_label')->label('المدة'),
                Tables\Columns\TextColumn::make('rate_limit')->label('حد السرعة')->default('—'),
                Tables\Columns\IconColumn::make('is_active')->label('مفعّلة')->boolean(),
                Tables\Columns\TextColumn::make('sort_order')->label('الترتيب')->sortable(),
            ])
            ->filters([
                Tables\Filters\TernaryFilter::make('is_active')->label('مفعّلة'),
            ])
            ->actions([
                \Filament\Actions\EditAction::make()->label('تعديل'),
                \Filament\Actions\DeleteAction::make()->label('حذف'),
            ])
            ->defaultSort('sort_order', 'asc')
            ->paginated([25, 50]);
    }

    /**
     * Convert stored GB into the friendlier (value, unit) pair for the
     * form: sub-GB quotas are shown in MB so 0.390625 → 400 MB.
     */
    public static function quotaParts(mixed $gb): array
    {
        if ($gb === null) {
            return ['value' => null, 'unit' => 'GB'];
        }

        $gb = (float) $gb;

        return $gb < 1
            ? ['value' => round($gb * 1024, 2), 'unit' => 'MB']
            : ['value' => $gb, 'unit' => 'GB'];
    }

    /** (value, unit) pair for the duration fields — hours kept exact. */
    public static function durationParts(?CyberPackage $record): array
    {
        $hours = $record?->effective_duration_hours ?? 24;

        return $hours % 24 === 0
            ? ['value' => intdiv($hours, 24), 'unit' => 'days']
            : ['value' => $hours, 'unit' => 'hours'];
    }

    /** Map the form's value+unit pairs back onto the real columns. */
    public static function mutateFormData(array $data): array
    {
        $data['data_limit_gb'] = ($data['data_value'] === null || $data['data_value'] === '')
            ? null
            : (($data['data_unit'] ?? 'GB') === 'MB'
                ? round(((float) $data['data_value']) / 1024, 6)
                : (float) $data['data_value']);

        $hours = ($data['duration_unit'] ?? 'days') === 'hours'
            ? (int) $data['duration_value']
            : (int) $data['duration_value'] * 24;
        $data['duration_hours'] = $hours;
        $data['duration_days'] = max(1, (int) ceil($hours / 24));

        unset($data['data_value'], $data['data_unit'], $data['duration_value'], $data['duration_unit']);

        return $data;
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListCyberPackages::route('/'),
            'create' => Pages\CreateCyberPackage::route('/create'),
            'edit' => Pages\EditCyberPackage::route('/{record}/edit'),
        ];
    }
}
