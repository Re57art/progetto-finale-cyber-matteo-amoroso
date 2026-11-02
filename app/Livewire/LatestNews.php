<?php

namespace App\Livewire;

use App\Services\HttpService;
use Illuminate\Support\Facades\RateLimiter;
use Livewire\Component;

class LatestNews extends Component
{
    public $selectedApi;

    public $news;

    protected $httpService;

    public function __construct()
    {
        $this->httpService = app(HttpService::class);
    }

    public function fetchNews()
    {
        $key = 'latest-news:'.(request()->user()?->id ?: request()->ip());

        if (RateLimiter::tooManyAttempts($key, 10)) {
            $this->news = 'Too many news requests. Please try again in '.RateLimiter::availableIn($key).' seconds.';

            return;
        }

        RateLimiter::hit($key, 60);

        if (filter_var($this->selectedApi, FILTER_VALIDATE_URL) === false) {
            $this->news = 'Invalid URL';

            return;
        }

        $this->news = json_decode($this->httpService->getRequest($this->selectedApi), true);

    }

    public function render()
    {
        return view('livewire.latest-news');
    }
}
