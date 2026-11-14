<?php

namespace App\Providers;

use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\ServiceProvider;

class RateLimitServiceProvider extends ServiceProvider
{
    public function register(): void {}

    public function boot(): void
    {
        RateLimiter::for('global', fn (Request $request) => Limit::perMinute(120)
            ->by($request->user()?->id ?: $request->ip())
        );

        RateLimiter::for('article-search', function (Request $request) {
            $key = $request->user()?->id ?: $request->ip();

            return [
                Limit::perSecond(1)->by('second:'.$key),
                Limit::perMinute(20)->by('minute:'.$key),
            ];
        });

        RateLimiter::for('article-create', fn (Request $request) => Limit::perHour(5)
            ->by($request->user()?->id ?: $request->ip())
        );

        RateLimiter::for('article-update', fn (Request $request) => Limit::perHour(10)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('article-delete', fn (Request $request) => Limit::perHour(10)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('career-submit', fn (Request $request) => Limit::perHour(3)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('review-actions', fn (Request $request) => Limit::perMinute(30)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('admin-actions', fn (Request $request) => Limit::perMinute(10)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('admin-dashboard', fn (Request $request) => Limit::perMinute(10)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('writer-dashboard', fn (Request $request) => Limit::perMinute(30)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('profile-update', fn (Request $request) => Limit::perMinute(10)
            ->by($request->user()?->id ?: $request->ip())
        );
        RateLimiter::for('article-browse', fn (Request $request) => Limit::perMinute(60)
            ->by($request->user()?->id ?: $request->ip())
        );
    }
}
