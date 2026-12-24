<?php

namespace App\Filament\Resources\CyberNetworkResource\Pages;

use App\Filament\Resources\CyberNetworkResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ListRecords;

class ListCyberNetworks extends ListRecords
{
    protected static string $resource = CyberNetworkResource::class;

    protected function getHeaderActions(): array
    {
        return [CreateAction::make()->label('شبكة جديدة')];
    }
}
