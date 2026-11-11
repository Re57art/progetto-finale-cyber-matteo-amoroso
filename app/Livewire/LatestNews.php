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
        $this->validate([
            'selectedApi' => ['required', 'string', 'in:it,gb,us'],
        ]);

        $key = 'latest-news:'.(request()->user()?->id ?: request()->ip());

        if (RateLimiter::tooManyAttempts($key, 10)) {
            $this->news = 'Too many news requests. Please try again in '.RateLimiter::availableIn($key).' seconds.';

            return;
        }

        RateLimiter::hit($key, 60);

        $url = 'https://newsapi.org/v2/top-headlines?country='.$this->selectedApi.'&apiKey='.config('services.newsapi.api_key');
        $this->news = json_decode($this->httpService->getRequest($url, auth()->user()), true);

    }

    public function render()
    {
        return view('livewire.latest-news');
    }
}
