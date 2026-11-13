<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    /**
     * Seed ai.* settings — flags default OFF so nothing changes until the
     * admin flips them. API keys are NOT seeded here (they must never
     * enter git): they live in .env / encrypted app_settings edited from
     * the AI Settings Filament page.
     */
    public function up(): void
    {
        $personas = [
            ['name' => 'سارة',   'role' => 'الدعم الفني',      'gender' => 'f', 'style' => 'ودودة وصبورة، تبسّط التقنية'],
            ['name' => 'ياسمين', 'role' => 'المبيعات',          'gender' => 'f', 'style' => 'حماسية وتشرح العروض'],
            ['name' => 'ريم',    'role' => 'قسم التسويق',       'gender' => 'f', 'style' => 'لطيفة وتعلن عن الجديد'],
            ['name' => 'زايد',   'role' => 'مهندس مبيعات',      'gender' => 'm', 'style' => 'واثق وعملي'],
            ['name' => 'رامي',   'role' => 'علاقات العملاء',    'gender' => 'm', 'style' => 'هادئ ويستمع جيداً'],
            ['name' => 'ريان',   'role' => 'مهندس شبكات',       'gender' => 'm', 'style' => 'تقني دقيق بكلمات بسيطة'],
            ['name' => 'إسلام',  'role' => 'مهندس شبكات',       'gender' => 'm', 'style' => 'مباشر وسريع الحلول'],
            ['name' => 'حمادة',  'role' => 'مهندس شبكات',       'gender' => 'm', 'style' => 'خبير ويشرح بالأمثلة'],
        ];

        $models = [
            ['id' => 'openai/gpt-oss-120b',    'provider' => 'groq'],
            ['id' => 'llama-3.3-70b-versatile','provider' => 'groq'],
            ['id' => 'allam-2-7b',             'provider' => 'groq'],
            ['id' => 'llama-3.1-8b-instant',   'provider' => 'groq'],
            ['id' => 'openai/gpt-oss-120b',    'provider' => 'openrouter'],
            ['id' => 'meta-llama/llama-3.3-70b-instruct', 'provider' => 'openrouter'],
        ];

        $settings = [
            ['key' => 'ai.assistant.enabled',   'value' => '0', 'type' => 'boolean', 'group' => 'ai', 'description' => 'تفعيل مساعد سايبر (نصي + صوتي)', 'is_public' => false],
            ['key' => 'ai.ocr.enabled',         'value' => '0', 'type' => 'boolean', 'group' => 'ai', 'description' => 'تفعيل قراءة إيصالات السداد بالـOCR', 'is_public' => false],
            ['key' => 'ai.qr.enabled',          'value' => '0', 'type' => 'boolean', 'group' => 'ai', 'description' => 'تفعيل مسح QR للكروت في تطبيق العميل', 'is_public' => false],
            ['key' => 'ai.rate_limit_per_day',  'value' => '50', 'type' => 'integer', 'group' => 'ai', 'description' => 'سقف رسائل المساعد لكل مستخدم يومياً', 'is_public' => false],
            ['key' => 'ai.personas',            'value' => json_encode($personas, JSON_UNESCAPED_UNICODE), 'type' => 'json', 'group' => 'ai', 'description' => 'شخصيات فريق سايبر (اسم/دور/جنس/أسلوب)', 'is_public' => false],
            ['key' => 'ai.models',              'value' => json_encode($models), 'type' => 'json', 'group' => 'ai', 'description' => 'سلسلة نماذج الذكاء الاصطناعي بالترتيب', 'is_public' => false],
            ['key' => 'ai.system_prompt',       'value' => '', 'type' => 'string', 'group' => 'ai', 'description' => 'شخصية المساعد الأساسية (فارغ = الافتراضي المدمج)', 'is_public' => false],
            ['key' => 'ai.groq_keys',           'value' => '', 'type' => 'string', 'group' => 'ai', 'description' => 'مفاتيح Groq لتطبيق العملاء (JSON array — تُحفظ مشفرة)', 'is_public' => false],
            ['key' => 'ai.groq_keys_owner',     'value' => '', 'type' => 'string', 'group' => 'ai', 'description' => 'مفاتيح Groq لتطبيق أصحاب الشبكات (JSON array)', 'is_public' => false],
            ['key' => 'ai.openrouter_keys',     'value' => '', 'type' => 'string', 'group' => 'ai', 'description' => 'مفاتيح OpenRouter لتطبيق العملاء (JSON array)', 'is_public' => false],
            ['key' => 'ai.openrouter_keys_owner','value' => '', 'type' => 'string', 'group' => 'ai', 'description' => 'مفاتيح OpenRouter لأصحاب الشبكات (JSON array)', 'is_public' => false],
            ['key' => 'ai.ocr_key_customer',    'value' => '', 'type' => 'string', 'group' => 'ai', 'description' => 'مفتاح OCR.Space لتطبيق العملاء', 'is_public' => false],
            ['key' => 'ai.ocr_key_owner',       'value' => '', 'type' => 'string', 'group' => 'ai', 'description' => 'مفتاح OCR.Space لأصحاب الشبكات', 'is_public' => false],
        ];

        foreach ($settings as $s) {
            DB::table('app_settings')->updateOrInsert(
                ['key' => $s['key']],
                $s + ['created_at' => now(), 'updated_at' => now()]
            );
        }
    }

    public function down(): void
    {
        DB::table('app_settings')->where('key', 'like', 'ai.%')->delete();
    }
};
