# PHP 7.4 is end-of-life, so no official image carries these security fixes.
# This stage is the official 7.4.33 image with PHP recompiled from its own
# signed source, with upstream's configure flags, plus every patch in patches/,
# applied in file-name order:
#
# - php-7.4-CVE-2026-109618-109619.patch (php2shell): the PHP security team's
#   own 7.4 backport, php-src commit 712e60f9edfd03f0960fc4fc3c2c375f42b90aa2
#   (branch PHP-7.4-CVE-2026-109618-109619), exported with git format-patch.
# - php-7.4-CVE-2026-126714.patch (session files are emptied before every
#   write) and php-7.4-CVE-2026-129289.patch (PHP-FPM drains unread request
#   bodies): upstream's PHP 8.2.36 fixes, php-src 41c0941a and 28014fd0,
#   cherry-picked onto 7.4.33 after the php2shell patch. There is no upstream
#   7.4 release of these; each patch's message says what the backport changed.
# - the CVE-2026-128988-150185, -150387, -150690, -150728, -151070 and -151083
#   patches and php-7.4-GHSA-626f-5vcj-8h2p.patch (CVE-2024-8928): upstream's
#   PHP 8.2.37 fixes, as backported to 7.4 by Remi Collet
#   (github.com/remicollet/php-src-security), plus his CVE-2024-8929 and
#   CVE-2025-1218 backports, which -151083 builds on. The GHSA one is named by
#   GHSA ID because it changes code the php2shell patch adds, and a CVE-2024
#   name would sort before that patch.
# - php-7.4-mysqlnd-row-cleanup.patch adapts the CVE-2024-8929 fix to 7.4, and
#   php-7.4-mysqlnd-big5.patch is php-src df4dd82e, an SQL injection upstream
#   fixed in 8.2 as an ordinary bug. The first must sort after the CVE-2024-8929
#   and CVE-2025-1218 patches.
# - the php-7.4-older-NN patches: the rest of the CVE fixes on Remi Collet's
#   branch that affect what this image builds, one file per CVE. They are
#   numbered because they must apply in that order, after the patches above.
#   README.md lists them.
# - php-7.4-prepared-column-count.patch: a crash when a prepared statement's
#   number of columns changes between two runs. php-src bfa69d27bc and ca5d4821
#   plus what 7.4 needs on top. It applies last.
#
# The php2shell patch changes inline code in Zend headers (HT_HASH_RESET, the
# zend_multiply.h overflow checks), so every extension is built on this stage,
# against those headers, rather than taken from Alpine's php7-* packages, built
# for Alpine's own PHP.
#
# This is a bridge until our apps move to PHP 8.
FROM php:7.4.33-fpm-alpine3.15@sha256:6e48c96408fe0835a0f8bd736692721f222aeac4cff0de102780687a768eb55c AS php-patched

COPY patches/ /usr/src/patches/

RUN set -eux; \
    # Alpine 3.15's final packages, so the libraries PHP links against
    # (libcurl, OpenSSL, libxml2) and the tools using them stay in step.
    apk upgrade --no-cache; \
    apk add --no-cache --virtual .build-deps $PHPIZE_DEPS argon2-dev coreutils curl-dev \
        gnu-libiconv-dev libsodium-dev libxml2-dev linux-headers oniguruma-dev openssl-dev \
        readline-dev sqlite-dev patch; \
    rm -vf /usr/include/iconv.h; \
    ln -sfv /usr/include/gnu-libiconv/*.h /usr/include/; \
    export CFLAGS="$PHP_CFLAGS" CPPFLAGS="$PHP_CPPFLAGS" LDFLAGS="$PHP_LDFLAGS"; \
    # The signed php-7.4.33.tar.xz, checked here rather than against the
    # base image's own PHP_SHA256.
    echo "924846abf93bc613815c55dd3f5809377813ac62a9ec4eb3778675b82a27b927 */usr/src/php.tar.xz" | sha256sum -c -; \
    docker-php-source extract; \
    cd /usr/src/php; \
    for p in /usr/src/patches/*.patch; do patch -p1 < "$p"; done; \
    # docker-php-ext-install compiles extensions from this tarball, so it has to
    # carry the patches too: one of them is for gd. PHP's signature no longer
    # matches it.
    XZ_OPT=-T0 tar -cJf /usr/src/php.tar.xz -C /usr/src --exclude=.docker-extracted php; \
    rm /usr/src/php.tar.xz.asc; \
    gnuArch="$(dpkg-architecture --query DEB_BUILD_GNU_TYPE)"; \
    ./configure --build="$gnuArch" --with-config-file-path="$PHP_INI_DIR" \
        --with-config-file-scan-dir="$PHP_INI_DIR/conf.d" --enable-option-checking=fatal \
        --with-mhash --with-pic --enable-ftp --enable-mbstring --enable-mysqlnd \
        --with-password-argon2 --with-sodium=shared --with-pdo-sqlite=/usr --with-sqlite3=/usr \
        --with-curl --with-iconv=/usr --with-openssl --with-readline --with-zlib --disable-phpdbg \
        --with-pear --disable-cgi --enable-fpm --with-fpm-user=www-data --with-fpm-group=www-data; \
    make -j "$(nproc)"; \
    find -type f -name '*.a' -delete; \
    # PEAR is plain PHP the base image already installed - don't install it over itself.
    sed -i '/^install_targets = /s/ install-pear//' Makefile; \
    make install; \
    find /usr/local -type f -perm '/0111' -exec sh -euxc 'strip --strip-all "$@" || :' -- '{}' +; \
    cd /; \
    docker-php-source delete; \
    rm -rf /usr/src/patches; \
    apk del --no-network .build-deps; \
    php --version

FROM php-patched AS builder

# Build the extensions php.ini loads, against the patched headers.
RUN apk update --no-cache; \
    apk add --no-cache libpng-dev zlib-dev icu-dev; \
    docker-php-ext-install -j$(nproc) bcmath calendar gd intl pdo_mysql sockets;

FROM php-patched AS app

RUN apk update --no-cache; \
    apk add --no-cache libpng icu-libs zlib tzdata sipp zip rrdtool; \
    mkdir -p /var/lib/php/session && chmod a+xw /var/lib/php/session; \
    mkdir -p /var/lib/php/wsdlcache && chmod a+xw /var/lib/php/wsdlcache;

# Composer runs on the patched PHP. Alpine's composer package would bring its
# own, unpatched PHP 8.0 with it.
COPY --from=composer:2.2.30@sha256:3d411d7de2b6e20e8869ddd13adefd218ba944f04af2875802ee269906181590 /usr/bin/composer /usr/bin/composer.phar
RUN printf '#!/bin/sh\nexec /usr/local/bin/php /usr/bin/composer.phar "$@"\n' > /usr/bin/composer; \
    chmod +x /usr/bin/composer;

# grab the built modules
COPY --from=builder /usr/local/lib/php/extensions/no-debug-non-zts-20190902/ /usr/lib/php7/modules/
COPY config/php.ini /etc/php/php.ini
COPY config/php-fpm.conf /etc/php/php-fpm.conf

# Fail the build if PHP, its extensions, php-fpm's config or composer don't
# start: CI builds arm64 but never runs it otherwise.
RUN set -eux; \
    php -c /etc/php/php.ini -r 'foreach (["bcmath", "calendar", "gd", "intl", "pdo_mysql", "sockets", "sodium"] as $e) if (!extension_loaded($e)) { fwrite(STDERR, "missing $e\n"); exit(1); }'; \
    php-fpm -c /etc/php/php.ini -y /etc/php/php-fpm.conf -t; \
    rm -f /var/log/php-fpm.log; \
    composer --version; \
    # CVE-2026-126714: a session write cut short (here by a 1 KB file size
    # limit) must not leave the tail of the longer session it replaced. Without
    # the patch the file ends up as the new session's start and the old one's end.
    # The session settings are given here so php.ini changes can't skip the check.
    d="$(mktemp -d)"; \
    php -c /etc/php/php.ini -d session.save_handler=files -d session.use_strict_mode=0 -d session.save_path="$d" -r 'session_id("t"); session_start(); $_SESSION["s"] = str_repeat("A", 4096);'; \
    (ulimit -f 2; php -c /etc/php/php.ini -d session.save_handler=files -d session.use_strict_mode=0 -d session.save_path="$d" -r 'session_id("t"); session_start(); $_SESSION["s"] = str_repeat("B", 8192);' >/dev/null 2>&1) || :; \
    b="$(tr -cd B < "$d/sess_t" | wc -c)"; \
    if [ "$b" -eq 0 ] || [ "$b" -ge 8192 ]; then echo "CVE-2026-126714 check: the session write was not cut short ($b of 8192 bytes written)" >&2; exit 1; fi; \
    if grep -q A "$d/sess_t"; then echo "CVE-2026-126714: a cut-short session write kept the old session's tail" >&2; exit 1; fi; \
    # CVE-2024-8928: the php2shell patch ends PHP on the spot when it runs out
    # of memory_limit, which must not leave its temporary files on the disk.
    mkdir "$d/tmp"; \
    n="$(php -c /etc/php/php.ini -d memory_limit=8M -d sys_temp_dir="$d/tmp" -r '$f = fopen("php://temp/maxmemory:0", "w+"); fwrite($f, "x"); fwrite(STDOUT, count(glob(sys_get_temp_dir() . "/*"))); str_repeat("A", 16 << 20); fwrite(STDOUT, " survived");' 2>/dev/null)" || :; \
    if [ "$n" != 1 ]; then echo "CVE-2024-8928 check: expected 1 temporary file and then an out-of-memory exit, got '$n'" >&2; exit 1; fi; \
    if [ -n "$(ls -A "$d/tmp")" ]; then echo "CVE-2024-8928: running out of memory left a temporary file behind" >&2; exit 1; fi; \
    rm -rf "$d"

WORKDIR /usr/share/nginx/html

CMD [ "/usr/local/sbin/php-fpm", "-c", "/etc/php/php.ini", "-y", "/etc/php/php-fpm.conf" ]
