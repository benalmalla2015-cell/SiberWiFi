<?php

namespace App\Filament\Widgets;

use App\Models\CyberAgentCommission;
use App\Models\CyberNetwork;
use App\Models\CyberOwnerEarning;
use App\Models\CyberPayoutRequest;
use App\Models\CyberUsageSession;
use Filament\Support\Icons\Heroicon;
use Filament\Widgets\StatsOverviewWidget;
use Filament\Widgets\StatsOverviewWidget\Stat;

class CyberStatsWidget extends StatsOverviewWidget
{
    protected ?string $heading = 'سايبرنت — التجوال';

    protected int | array | null $columns = 4;

    protected static ?int $sort = 3;

    protected function getStats(): array
    {
        $active = $this->safe(fn () =>
            CyberNetwork::where('status', CyberNetwork::STATUS_ACTIVE)->count());

        $todayBytes = $this->safe(fn () => (int) CyberUsageSession::query()
            ->whereDate('started_at', today())
            ->selectRaw('COALESCE(SUM(bytes_in + bytes_out), 0) as t')
            ->value('t'));

        $agentCommissions = $this->safe(fn () => (float) CyberAgentCommission::query()
            ->whereMonth('created_at', now()->month)
            ->whereYear('created_at', now()->year)
            ->where('status', '!=', CyberAgentCommission::STATUS_VOID)
            ->sum('amount'));

        $ownerEarnings = $this->safe(fn () => (float) CyberOwnerEarning::query()
            ->whereMonth('created_at', now()->month)
            ->whereYear('created_at', now()->year)
            ->sum('amount'));

        $pendingPayouts = $this->safe(fn () =>
            CyberPayoutRequest::pending()->count());

        return [
            Stat::make('الشبكات المنضمة', $this->safe(fn () => CyberNetwork::count()))
                ->description("{$active} معتمدة")
                ->descriptionIcon(Heroicon::Signal)
                ->icon(Heroicon::Signal)
                ->color('primary'),

            Stat::make('استهلاك اليوم', $this->formatGb($todayBytes))
                ->description('مجموع البيانات عبر الشبكات')
                ->descriptionIcon(Heroicon::ChartBar)
                ->icon(Heroicon::ChartBar)
                ->color('info'),

            Stat::make('عمولات الشهر', number_format($agentCommissions) . ' ر.ي')
                ->description('عمولات البقالة + أرباح الشبكات: ' . number_format($ownerEarnings))
                ->descriptionIcon(Heroicon::CurrencyDollar)
                ->icon(Heroicon::CurrencyDollar)
                ->color('success'),

            Stat::make('طلبات سحب معلّقة', $pendingPayouts)
                ->description('بانتظار المعالجة')
                ->descriptionIcon(Heroicon::Banknotes)
                ->icon(Heroicon::Banknotes)
                ->color($pendingPayouts > 0 ? 'warning' : 'secondary'),
        ];
    }

    private function formatGb(int $bytes): string
    {
        return round($bytes / 1024 ** 3, 2) . ' GB';
    }

    /** Never let a missing/unmigrated table break the dashboard. */
    private function safe(callable $fn): mixed
    {
        try {
            return $fn();
        } catch (\Throwable) {
            return 0;
        }
    }
}
