# PHP Docker image

Simple build for docker with additional modules from source. Examples for compose etc on usage.

## PHP 7.4 security patches

PHP 7.4 is end-of-life, so the image recompiles the official 7.4.33 image's PHP with the security fixes in `patches/`, applied in file-name order:

- From 7.4.33-0.3.8, CVE-2026-109618 and CVE-2026-109619 (php2shell): the PHP security team's own 7.4 backport, `git format-patch -1 712e60f9` from php-src.
- From 7.4.33-0.3.9, CVE-2026-126714: a session file is emptied before every write, so a write that is cut short can no longer leave part of the previous session behind for PHP to unserialise. Upstream fixed it in PHP 8.2.36 (php-src 41c0941a) and published no 7.4 fix; the patch is that commit cherry-picked onto 7.4.33, unaltered apart from its context.
- From 7.4.33-0.3.9, CVE-2026-129289: PHP-FPM no longer lets unread bytes of one request's body be read as a new request on a connection the front end keeps open. Upstream fixed it in PHP 8.2.36 (php-src 28014fd0) and published no 7.4 fix; the patch is that commit cherry-picked onto 7.4.33, with its two tests using `strpos()` in place of `str_contains()`, which 7.4 does not have.
- From 7.4.33-0.3.10, the PHP 8.2.37 fixes (NHS cyber alert CC-4926) for code this image contains, as backported to 7.4 by Remi Collet in [php-src-security](https://github.com/remicollet/php-src-security):
  - CVE-2026-151070: SQL injection through `PDO::quote()` and emulated prepares on a gb18030 connection.
  - CVE-2026-128988: `escapeshellarg()` and `escapeshellcmd()` mishandling multibyte characters. The same commit fixes CVE-2026-150185, which only affects thread-safe builds, and this isn't one.
  - CVE-2024-8928: temporary files left on the disk when a request ends abnormally. The php2shell patch made this easier to hit, because it ends the worker on the spot at `memory_limit`.
  - CVE-2026-151083: mysqlnd reading past the end of packets from a malicious MySQL server. It builds on two earlier fixes for the same problem that 7.4.33 never got, CVE-2024-8929 and CVE-2025-1218, so those are in too.
  - CVE-2026-150728: the session files handler using a session ID in a path before checking it.
  - CVE-2026-150690: OPcache shared memory type confusion. `opcache.so` is in the image but not loaded.
  - CVE-2026-150387: XSS in the sample FPM status page, which is in the image but not served.
- From 7.4.33-0.3.10, two more mysqlnd fixes:
  - `php-7.4-mysqlnd-row-cleanup.patch`: adapts the CVE-2024-8929 fix to how PHP 7.4 cleans up a malformed row. This patch is our own.
  - `php-7.4-mysqlnd-big5.patch`: SQL injection on a big5 connection, the same kind as CVE-2026-151070. Upstream fixed it in PHP 8.2 as an ordinary bug (php-src df4dd82e).
- From 7.4.33-0.3.10, the older CVE fixes that 7.4.33 never got, for the parts this image builds. They come from the same branch, one `php-7.4-older-NN-CVE-….patch` file per CVE, 41 in all. The numbers keep them in the order they must be applied:
  - PHP-FPM: CVE-2026-129291 (code running in a worker could become root), CVE-2026-91768 (`listen.allowed_clients` compared only part of an IPv6 address), CVE-2024-9026 (workers could alter log lines), CVE-2026-6735 and CVE-2026-129292 (XSS in the status page).
  - Requests and sessions: CVE-2024-8925 (multipart boundaries), CVE-2023-0662 (the half the php2shell patch doesn't have: one warning per request for too many uploads, not one per file), CVE-2024-2756 (`__Host-` and `__Secure-` cookies), CVE-2026-115560 (upload progress off by default).
  - Passwords: CVE-2023-0567 and CVE-2024-3096 (`password_verify()` accepting a wrong password).
  - HTTP and TLS connections made by PHP's own streams, such as `file_get_contents()`: CVE-2024-11234, CVE-2025-1217, CVE-2025-1219, CVE-2025-1220, CVE-2025-1734, CVE-2025-1736, CVE-2025-1861, CVE-2026-91766, CVE-2026-91767, CVE-2026-91769, CVE-2026-93682, CVE-2026-127960, CVE-2026-128064. The curl extension doesn't use this code.
  - Phar: CVE-2023-3824, CVE-2026-6103, CVE-2026-7260, CVE-2026-128090. XML: CVE-2023-3823. PDO SQLite: CVE-2022-31631. Images: CVE-2025-14177 (`getimagesize()`), CVE-2026-9672 (GIF files in gd).
  - Core and standard functions: CVE-2023-0568, CVE-2024-5458, CVE-2024-11233, CVE-2025-14178, CVE-2026-7258, CVE-2026-7568, CVE-2026-14355, CVE-2026-92842, CVE-2026-129496.

  Three of these files are more than the branch's own commit for that CVE, and each says why in its message:
  - CVE-2025-1219 also keeps the charset when a response header has no space in it. That correction is ours.
  - CVE-2026-93682 includes the later upstream commit that corrects it.
  - CVE-2026-91766 is adapted, because upstream's change sits next to a redirect change (GH-11274) that isn't included.

  The rest of the branch is left out: it is for parts not built here, or has no CVE and none of these fixes needs it. Four of the fixes left out are security advisories without a CVE that do affect parts built here: GHSA-wg4p-4hqh-c3g9 (XML parser), GHSA-www2-q4fc-65wf (DNS functions), GHSA-ch8v-r6jh-4vvr (`FILTER_SANITIZE_ENCODED`) and GHSA-4w77-75f9-2c8w (the `php -S` development server).

- From 7.4.33-0.3.10, `php-7.4-prepared-column-count.patch`: PHP crashed when a prepared statement was run again after its number of columns had changed, for example a `SELECT *` after a migration added a column. PDO's default settings were affected. It has no CVE. The patch combines two upstream fixes (php-src bfa69d27bc and ca5d4821) with two changes 7.4 needs.

The other 8.2.37 fixes don't apply: the Apache module (CVE-2026-151113, CVE-2026-150630), SOAP (CVE-2026-151055, CVE-2026-151056) and PDO Firebird (CVE-2026-151112) aren't built here, and 7.4 has neither the OPcache JIT (CVE-2026-150691) nor the time zone code behind CVE-2026-150739.

The image's `/usr/src/php.tar.xz` is the patched source, so `docker-php-ext-install` builds extensions with these fixes. It doesn't have the fixes for parts not built here. SOAP, PostgreSQL, LDAP, PDO dblib and PDO Firebird all have known CVEs, so add their fixes from the same branch to `patches/` before building any of them.

Extensions must be built from this image (`docker-php-ext-install`), not copied in from another one, because the php2shell patch changes inline code in the Zend headers. Composer runs on the patched PHP too.

`php -v` still says 7.4.33. To tell a patched image apart, `php -i | grep max_multipart_body_parts` prints a line only when the php2shell patch is in. The build fails without the CVE-2026-126714 and CVE-2024-8928 fixes: its last step cuts a session write short and checks that nothing of the old session is left, then runs PHP out of memory and checks that its temporary file is gone.

The php2shell backport changes three behaviours:

- A script that runs out of `memory_limit` now ends its php-fpm worker on the spot, without running shutdown functions, destructors or session writes. nginx answers 502 instead of 500, php-fpm logs the `Allowed memory size` error and `child N exited with code 1`, and the worker is replaced straight away.
- A multipart request with more parts than `max_input_vars` + `max_file_uploads` (1,020 here) has the extra parts dropped, with a warning.
- Session upload progress no longer works, whatever `session.upload_progress.enabled` says. That is the CVE-2026-109619 path.

The CVE-2026-126714 backport changes one: if PHP cannot empty a session file before writing it, the write fails with an `ftruncate() failed` warning instead of going ahead. A write that is cut short still loses that request's session changes, but no longer leaves two sessions mixed in one file.

The CVE-2026-129289 backport changes nothing behind a front end that closes the FastCGI connection after each request, as nginx does unless `fastcgi_keep_conn` is on. With connection reuse, PHP-FPM now reads and discards whatever a script left unread of its request body before taking the next request, and closes the connection instead if the last request's input stopped part-way through a FastCGI record.

The CVE-2026-128988 backport changes what `escapeshellcmd()` and `escapeshellarg()` return, not what the shell makes of it. `escapeshellcmd()` now puts an empty quoted string (`''`, or `""` inside double quotes) between a non-ASCII character and a digit or escaped character after it. `escapeshellarg()` does so only before a digit that ends the argument or comes before a single quote: `'café5'` becomes `'café''5'`.

The older CVE fixes change these:

- Passwords: `password_hash()` with bcrypt returns NULL, with a warning, if the password contains a NUL byte. It used to ignore everything after that byte. This matters if a password is hashed to raw binary before it is passed in.
- PHP's own HTTP streams, such as `file_get_contents('https://…')`, not the curl extension:
  - `Authorization` and `Cookie` headers set by the script are no longer sent on after a redirect to another scheme, host or port. That includes http to https on the same host. Other headers, such as `X-Api-Key`, still are.
  - A response fails if one of its headers has no colon or has a space in its name, or if its status line is very long.
  - Custom headers given as one string must be separated by `\r\n`. With only `\n`, PHP no longer notices a `Host` or `User-Agent` after the first line and sends its own as well.
  - An empty `Location` header redirects to `/`. It used to be ignored.
- TLS from any PHP stream, including PDO MySQL when it checks the server's certificate: if the certificate lists DNS names, one of them must match. PHP no longer falls back to the common name.
- Requests: cookies and other input whose name only becomes `__Host-…` or `__Secure-…` after PHP rewrites it are dropped. A multipart boundary over 5,116 bytes is refused, with no `$_POST` or `$_FILES`.
- `fsockopen()` and `stream_socket_client()` fail if the host contains a NUL byte. `FILTER_VALIDATE_URL` now applies all its checks to URLs with an IPv6 host.
- Phar: if a `.pubkey` file sits next to an archive, the archive must be signed with OpenSSL.

To drop the patches once our apps are on a supported PHP, base the stages on that version's official image again, delete the php-patched stage and `patches/`, and update the extension directory the app stage copies from. The CVE-2026-126714 check at the end of the Dockerfile can stay: a fixed PHP passes it. The CVE-2024-8928 one relies on `memory_limit` ending PHP on the spot, so check it still holds on the new version.

## Version

Build versions are tracked using semver. Major.minor.bug.

### Major

If major changes, backward compatibility is not guaranteed.

### Minor

New feature (for example additional PHP module). Every effort to maintain backward compatibility will be made.

See Dockerfile for the list of added modules.

### Bug

No new feature - bug fix update.

## Build

This will build x86 and arm. The version number is `<phpversion>-<thisbuildversion>`.

```sh
docker buildx prune
docker buildx build --platform linux/amd64,linux/arm64 -t tinpotnick/php:7.4.33-0.3.10 . --push
```
