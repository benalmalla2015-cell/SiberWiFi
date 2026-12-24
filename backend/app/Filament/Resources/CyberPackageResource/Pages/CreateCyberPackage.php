<?php

namespace App\Filament\Resources\CyberPackageResource\Pages;

use App\Filament\Resources\CyberPackageResource;
use Filament\Resources\Pages\CreateRecord;

class CreateCyberPackage extends CreateRecord
{
    protected static string $resource = CyberPackageResource::class;

    protected function mutateFormDataBeforeCreate(array $data): array
    {
        return CyberPackageResource::mutateFormData($data);
    }
}
