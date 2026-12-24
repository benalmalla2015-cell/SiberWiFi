<?php

namespace App\Filament\Resources\CyberPackageResource\Pages;

use App\Filament\Resources\CyberPackageResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ListRecords;

class ListCyberPackages extends ListRecords
{
    protected static string $resource = CyberPackageResource::class;

    protected function getHeaderActions(): array
    {
        return [CreateAction::make()->label('باقة جديدة')];
    }
}
