<?php

namespace App\Support;

use Illuminate\Support\Facades\Log;

class AuditLog
{
    /** Write a structured audit event without sensitive user supplied content. */
    public static function record(string $event, array $context = []): void
    {
        Log::info('audit.'.$event, array_merge([
            'actor_id' => auth()->id(),
            'ip' => request()->ip(),
            'user_agent' => request()->userAgent(),
        ], $context));
    }
}
