<?php

namespace App\Filament\Resources\CyberPackageResource\Pages;

use App\Filament\Resources\CyberPackageResource;
use Filament\Resources\Pages\EditRecord;

class EditCyberPackage extends EditRecord
{
    protected static string $resource = CyberPackageResource::class;

    protected function mutateFormDataBeforeSave(array $data): array
    {
        return CyberPackageResource::mutateFormData($data);
    }
}
