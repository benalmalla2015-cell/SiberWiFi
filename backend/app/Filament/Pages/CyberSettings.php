<?php

namespace App\Filament\Pages;

use App\Models\AppSetting;
use Filament\Actions\Action;
use Filament\Forms\Components\TagsInput;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Concerns\InteractsWithForms;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;

/**
 * CyberNet roaming platform knobs — stored as cyber.* keys in
 * app_settings (group 'cyber'), editable here rather than through
 * the generic AppSetting resource.
 */
class CyberSettings extends Page
{
    use InteractsWithForms;

    protected static string|\BackedEnum|null $navigationIcon = 'heroicon-o-globe-alt';
    protected static ?string $navigationLabel = 'إعدادات سايبرنت';
    protected static string|\UnitEnum|null $navigationGroup = 'الإعدادات';
    protected static ?int $navigationSort = 6;
    protected string $view = 'filament.pages.cyber-settings';

    public ?array $data = [];

    public function mount(): void
    {
        $hosts = json_decode((string) AppSetting::get('cyber.api_hosts', '[]'), true);

        $this->form->fill([
            'cyber.commission_pct' => (float) AppSetting::get('cyber.commission_pct', 10),
            'cyber.agent_commission_pct' => (float) AppSetting::get('cyber.agent_commission_pct', 10),
            'cyber.api_hosts' => is_array($hosts) ? $hosts : [],
        ]);
    }

    public function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('العمولات')
                ->schema([
                    TextInput::make('cyber.commission_pct')
                        ->label('عمولة المنصة من الاستهلاك')
                        ->numeric()->minValue(0)->maxValue(100)->suffix('%')
                        ->helperText('تُقتطع من قيمة البيانات المستهلكة على كل شبكة'),
                    TextInput::make('cyber.agent_commission_pct')
                        ->label('عمولة البقالة من الشحن')
                        ->numeric()->minValue(0)->maxValue(100)->suffix('%')
                        ->helperText('تُضاف لرصيد البقالة عند كل شحن SIM'),
                ])->columns(2),

            Section::make('الحديقة المسورة (Walled Garden)')
                ->schema([
                    TagsInput::make('cyber.api_hosts')
                        ->label('القائمة البيضاء للمضيفين')
                        ->placeholder('api.saiberwifi.net')
                        ->helperText('نطاقات/عناوين يسمح الميكروتك بالوصول إليها قبل تفعيل باقة — Enter بعد كل مضيف'),
                ]),
        ])->statePath('data');
    }

    public function save(): void
    {
        $data = $this->form->getState();

        $this->put('cyber.commission_pct',
            (string) ($data['cyber.commission_pct'] ?? 10), 'decimal');
        $this->put('cyber.agent_commission_pct',
            (string) ($data['cyber.agent_commission_pct'] ?? 10), 'decimal');
        $this->put('cyber.api_hosts',
            json_encode(array_values($data['cyber.api_hosts'] ?? [])), 'json');

        Notification::make()->title('حُفظت إعدادات سايبرنت')->success()->send();
    }

    private function put(string $key, string $value, string $type): void
    {
        AppSetting::updateOrCreate(['key' => $key], [
            'value' => $value, 'type' => $type, 'group' => 'cyber', 'is_public' => false,
        ]);
    }

    protected function getFormActions(): array
    {
        return [Action::make('save')->label('حفظ')->action('save')];
    }
}
