# CyberBlog – Web Security Lab

Six vulnerabilities in a Laravel blog, each one exploited with a custom tool or a manual attack, then fixed and re-tested.
Final project of the Hackademy cybersecurity specialization.

Full write-up with screenshots (Italian): [CyberBlog-Docs.pdf](docs/CyberBlog-Docs.pdf)

## Results at a glance

| # | Vulnerability | How I exploited it | Fix | Result after the fix |
|---|---------------|--------------------|-----|----------------------|
| 1 | Missing rate limiting (DoS) | **BlackTide**, my own Bash load-testing tool: 10,000 requests, 200 in parallel, 50 KB search payloads | Global limit of 120 requests/minute per user or IP, stricter limits on search, article writes, role requests and email actions; max length on the search field | 3,868 requests rejected with HTTP 429; slowest response down from 29.7 s to 6.7 s |
| 2 | Critical actions over GET (CSRF) | A fake notification email with a hidden link that makes user 7 an admin when a logged-in admin clicks it | Role changes moved from GET links to PATCH forms with a CSRF token | The same link now returns 405 Method Not Allowed |
| 3 | No audit logging | – | Audit log for login, registration, logout, article create/edit/delete and role changes: event, user, IP, user agent | Every critical action is traceable |
| 4 | SSRF via input tampering | Edited a `<select>` in the browser so the server fetched `internal.finance:8001/user-data.php` and returned financial data | Only country codes (`it`, `gb`, `us`) accepted; the NewsAPI URL is built on the server; outbound requests restricted by host and role | Validation error, no data leaked |
| 5 | Stored XSS | Intercepted the article form with Burp Suite and injected an `<img onerror>` payload into the body | HTMLPurifier (`mews/purifier`) with an allowlist matching TinyMCE output, applied on save and on display | Payload stripped; old infected articles also neutralized |
| 6 | Mass assignment | Added hidden `is_admin` / `is_revisor` / `is_writer` fields to the profile form and became admin | Role fields removed from `$fillable`; controller saves only validated data | Injected fields ignored, admin area returns "Not Authorized" |

## Highlights

### BlackTide (`XXX-AttackTools/dos/blacktide.sh`)

A configurable Bash load-testing script built on `curl` and `xargs -P`:

- target URL, total requests (`-r`), parallel requests (`-p`) and payload size (`-s`) as arguments
- measures the baseline response time and sets an adaptive timeout (or a manual one with `MIN_TIMEOUT` / `MAX_TIMEOUT`)
- logs every request to CSV (timestamp, ID, status code, response time, payload size) and prints live progress

Example:

```bash
MAX_TIMEOUT=30 MIN_TIMEOUT=30 ./blacktide.sh \
    http://cyber.blog:8000/articles/search \
    -r 10000 \
    -p 200 \
    -s 50000
```

The CSV logs of the three test runs are in `XXX-AttackTools/dos/`.

### Before and after: DoS on the search route

| Outcome | Before the fix | After the fix |
|---------|----------------|---------------|
| HTTP 200 | 78 | 0 |
| HTTP 429 (rate limited) | 0 | 3,868 |
| HTTP 302 (validation) | 0 | 11 |
| Client timeout | 9,922 | 6,121 |
| Slowest response | 29,740 ms | 6,671 ms |

Rate limiting alone doesn't stop a DDoS: in production this would also need connection limits, caching and protection at the reverse proxy.

## Known issues

- **Broken access control (found during recon, out of scope):** articles waiting for approval are reachable by anyone who knows the slug, e.g. `/articles/show/<slug>`.

## Stack

Laravel 12, Livewire 3, Fortify, Scout + TNTSearch, TinyMCE, HTMLPurifier · Burp Suite, Bash, curl

## Running it locally

Requirements: PHP 8.4+, Composer, Node.js, MySQL.

```bash
git clone https://github.com/Re57art/progetto-finale-cyber-matteo-amoroso.git cyberblog
cd cyberblog

composer install
npm install
npm run build

cp .env.example .env
php artisan key:generate
php artisan migrate --seed
```

Set your MySQL credentials in `.env` before migrating. The news feature needs a [NewsAPI](https://newsapi.org) key in `NEWSAPI_API_KEY`.

The lab uses three local hostnames: add them to `/etc/hosts`, pointing to `127.0.0.1`.

```
127.0.0.1 cyber.blog internal.admin internal.finance
```

Start the blog on port 8000. Users, writers and revisors use `http://cyber.blog:8000`; the admin area only answers on `http://internal.admin:8000`.

```bash
php artisan serve --host=127.0.0.1 --port=8000
```

The vulnerable "internal" financial service (`YYY-FinancialApp/`) runs separately on port 8001:

```bash
php -S internal.finance:8001 -t YYY-FinancialApp
```

> This repository contains deliberately vulnerable code and attack tools for a local training lab. Don't deploy it or point the tools at systems you don't own.
