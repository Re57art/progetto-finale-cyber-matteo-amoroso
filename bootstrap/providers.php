<?php

use App\Providers\AppServiceProvider;
use App\Providers\FortifyServiceProvider;
use App\Providers\RateLimitServiceProvider;
use Laravel\Scout\ScoutServiceProvider;
use TeamTNT\Scout\TNTSearchScoutServiceProvider;

return [
    AppServiceProvider::class,
    FortifyServiceProvider::class,
    ScoutServiceProvider::class,
    TNTSearchScoutServiceProvider::class,
    RateLimitServiceProvider::class,
];
