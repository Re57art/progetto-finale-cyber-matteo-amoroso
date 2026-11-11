<?php

namespace App\Services;

use App\Models\User;
use GuzzleHttp\Client;
use GuzzleHttp\Exception\RequestException;

class HttpService
{
    protected $client;

    protected $refererHeader; // Intestazione Referer

    public function __construct()
    {
        $this->refererHeader = config('app.url');
        $this->client = new Client;
    }

    public function getRequest(string $url, ?User $user = null)
    {
        $parsedUrl = parse_url($url);
        if ($parsedUrl === false || ! isset($parsedUrl['scheme'], $parsedUrl['host'])) {
            return json_encode(['error' => 'Invalid URL']);
        }

        $host = strtolower($parsedUrl['host']);
        $port = $parsedUrl['port'] ?? null;
        $hasCredentials = isset($parsedUrl['user']) || isset($parsedUrl['pass']);

        $isNewsApi = $host === 'newsapi.org' && $parsedUrl['scheme'] === 'https';
        $isAdminFinanceRequest = $host === 'internal.finance'
            && $port === 8001
            && $parsedUrl['scheme'] === 'http'
            && (bool) $user?->is_admin;

        if ($hasCredentials || (! $isNewsApi && ! $isAdminFinanceRequest)) {
            return json_encode(['error' => 'Request target not authorized']);
        }

        // Aggiungi l'intestazione Referer per le richieste al server locale
        $options['headers'] = ['Referer' => $this->refererHeader];

        try {
            $response = $this->client->request('GET', $url, $options + ['allow_redirects' => false, 'connect_timeout' => 3, 'timeout' => 5]);

            return $response->getBody()->getContents();
        } catch (RequestException $e) {
            return 'Something went wrong: '.$e->getMessage();
        }
    }
}
