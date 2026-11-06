<?php

namespace App\Listeners;

use App\Support\AuditLog;
use Illuminate\Auth\Events\Failed;
use Illuminate\Auth\Events\Login;
use Illuminate\Auth\Events\Logout;
use Illuminate\Auth\Events\Registered;

class LogAuthenticationEvent
{
    public function handle(Login|Logout|Failed|Registered $event): void
    {
        if ($event instanceof Login) {
            AuditLog::record('login', ['user_id' => $event->user->id, 'guard' => $event->guard]);
        } elseif ($event instanceof Logout) {
            AuditLog::record('logout', ['user_id' => $event->user?->id, 'guard' => $event->guard]);
        } elseif ($event instanceof Failed) {
            AuditLog::record('login_failed', ['username' => $event->credentials['email'] ?? null, 'guard' => $event->guard]);
        } else {
            AuditLog::record('sign_in', ['user_id' => $event->user->id]);
        }
    }
}
