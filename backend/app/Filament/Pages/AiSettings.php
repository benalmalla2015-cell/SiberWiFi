<?php

namespace App\Filament\Pages;

use App\Models\AppSetting;
use Filament\Actions\Action;
use Filament\Forms\Components\TagsInput;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Forms\Concerns\InteractsWithForms;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Illuminate\Support\Facades\Crypt;

/**
 * AI settings panel — switches + per-app key pools.
 * Keys are stored Crypt-encrypted in app_settings and always masked
 * on display; the raw value never renders in the admin HTML.
 */
class AiSettings extends Page
{
    use InteractsWithForms;

    protected static string|\BackedEnum|null $navigationIcon = 'heroicon-o-sparkles';
    protected static ?string $navigationLabel = 'إعدادات الذكاء الاصطناعي';
    protected static string|\UnitEnum|null $navigationGroup = 'الإعدادات';
    protected static ?int $navigationSort = 2;
    protected string $view = 'filament.pages.ai-settings';

    public ?array $data = [];

    private const KEY_FIELDS = [
        'ai.groq_keys', 'ai.groq_keys_owner',
        'ai.openrouter_keys', 'ai.openrouter_keys_owner',
        'ai.ocr_key_customer', 'ai.ocr_key_owner',
    ];

    public function mount(): void
    {
        $flags = [];
        foreach (['ai.assistant.enabled', 'ai.ocr.enabled', 'ai.qr.enabled'] as $k) {
            $flags[$k] = AppSetting::get($k, '0') === '1';
        }

        $this->form->fill($flags + [
            'ai.rate_limit_per_day' => (int) AppSetting::get('ai.rate_limit_per_day', 50),
            'ai.system_prompt'      => (string) AppSetting::get('ai.system_prompt', ''),
            'ai.personas'           => (string) AppSetting::get('ai.personas', '[]'),
            'ai.models'             => (string) AppSetting::get('ai.models', '[]'),
        ]);
    }

    public function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('المفاتيح')
                ->schema([
                    Toggle::make('ai.assistant.enabled')->label('مساعد سايبر (نصي + صوتي)'),
                    Toggle::make('ai.ocr.enabled')->label('قراءة الإيصالات OCR'),
                    Toggle::make('ai.qr.enabled')->label('مسح QR للكروت'),
                    TextInput::make('ai.rate_limit_per_day')->numeric()->label('سقف الرسائل اليومية لكل مستخدم'),
                ]),

            Section::make('مفاتيح تطبيق العملاء')
                ->schema([
                    TagsInput::make('ai.groq_keys')->label('مفاتيح Groq')->helperText('تُخزَّن مشفرة — الترتيب = ترتيب الاحتياط'),
                    TagsInput::make('ai.openrouter_keys')->label('مفاتيح OpenRouter'),
                    TextInput::make('ai.ocr_key_customer')->label('مفتاح OCR.Space')->password()->revealable(false),
                ]),

            Section::make('مفاتيح تطبيق أصحاب الشبكات')
                ->schema([
                    TagsInput::make('ai.groq_keys_owner')->label('مفاتيح Groq'),
                    TagsInput::make('ai.openrouter_keys_owner')->label('مفاتيح OpenRouter'),
                    TextInput::make('ai.ocr_key_owner')->label('مفتاح OCR.Space')->password()->revealable(false),
                ]),

            Section::make('الشخصيات والنماذج')
                ->schema([
                    Textarea::make('ai.personas')->label('الشخصيات (JSON)')->rows(8)
                        ->helperText('[{"name":"سارة","role":"الدعم الفني","gender":"f","style":"ودودة"}, ...]'),
                    Textarea::make('ai.models')->label('سلسلة النماذج (JSON)')->rows(6)
                        ->helperText('[{"id":"openai/gpt-oss-120b","provider":"groq"}, ...]'),
                    Textarea::make('ai.system_prompt')->label('شخصية المساعد (نظام)')->rows(4)
                        ->helperText('فارغ = النص الافتراضي المدمج'),
                ]),
        ])->statePath('data');
    }

    public function save(): void
    {
        $data = $this->form->getState();

        foreach (['ai.assistant.enabled', 'ai.ocr.enabled', 'ai.qr.enabled'] as $k) {
            $this->put($k, !empty($data[$k]) ? '1' : '0', 'boolean');
        }

        $this->put('ai.rate_limit_per_day', (string) ($data['ai.rate_limit_per_day'] ?? 50), 'integer');
        $this->put('ai.system_prompt', (string) ($data['ai.system_prompt'] ?? ''), 'string');
        $this->put('ai.personas', $this->jsonOrRaw($data['ai.personas']), 'json');
        $this->put('ai.models', $this->jsonOrRaw($data['ai.models']), 'json');

        foreach (self::KEY_FIELDS as $k) {
            $incoming = $data[$k] ?? null;
            if ($incoming === null || $incoming === [] || $incoming === '') {
                continue; // keep existing secret
            }
            $value = is_array($incoming) ? json_encode(array_values($incoming)) : (string) $incoming;
            $this->put($k, Crypt::encryptString($value), 'string');
        }

        Notification::make()->title('حُفظت إعدادات الذكاء الاصطناعي')->success()->send();
    }

    private function put(string $key, string $value, string $type): void
    {
        AppSetting::updateOrCreate(['key' => $key], [
            'value' => $value, 'type' => $type, 'group' => 'ai', 'is_public' => false,
        ]);
    }

    private function jsonOrRaw(?string $raw): string
    {
        $raw = (string) $raw;
        json_decode($raw);
        return json_last_error() === JSON_ERROR_NONE ? $raw : '[]';
    }

    protected function getFormActions(): array
    {
        return [Action::make('save')->label('حفظ')->action('save')];
    }
}
