#!/bin/sh

set -e

. mail-toaster.sh

export TACHYON_VERSION=${TACHYON_VERSION:-"latest"}

export JAIL_START_EXTRA=""
export JAIL_CONF_EXTRA=""
export JAIL_FSTAB=""

mt6-include php
mt6-include nginx

PHP_VER="84"
TACHYON_WWW="/usr/local/www/tachyon"
TACHYON_UPDATE="/usr/local/sbin/tachyon-update.sh"

install_tachyon_update()
{
	store_exec "$STAGE_MNT$TACHYON_UPDATE" <<'EO_TACHYON_UPDATE'
#!/bin/sh

set -e
umask 022

TACHYON_WWW=${TACHYON_WWW:-/usr/local/www/tachyon}
_releases="https://github.com/kimusan/Tachyon/releases"
_version=${1:-latest}

if [ "$_version" = "latest" ]; then
	_url="$_releases/latest/download/tachyon-latest.tar.gz"
else
	_url="$_releases/download/v$_version/tachyon-$_version.tar.gz"
fi

_tmp=$(mktemp -d "${TMPDIR:-/tmp}/tachyon-update.XXXXXX")
trap 'rm -rf "$_tmp"' EXIT

fetch -o "$_tmp/tachyon.tar.gz" "$_url"
mkdir "$_tmp/src"
tar -xz --no-same-owner -C "$_tmp/src" -f "$_tmp/tachyon.tar.gz"

_new=$(cat "$_tmp/src/data/VERSION")
if [ ! -d "$_tmp/src/tachyon/v/$_new" ]; then
	echo "$_url has no tachyon/v/$_new" >&2
	exit 1
fi

_installed=""
if [ -f "$TACHYON_WWW/index.php" ]; then
	_installed=$(sed -n "s/.*define('APP_VERSION', '\([^']*\)').*/\1/p" "$TACHYON_WWW/index.php")
fi

if [ "$_new" = "$_installed" ]; then
	echo "tachyon $_installed is current"
	exit 0
fi

echo "installing tachyon $_new"

# index.php names the version directory: the new one goes in before
# index.php changes, and the old one leaves after.
mkdir -p "$TACHYON_WWW/tachyon/v"
rm -rf "$TACHYON_WWW/tachyon/v/$_new"
mv "$_tmp/src/tachyon/v/$_new" "$TACHYON_WWW/tachyon/v/"

# data/ stays behind and include.php is ours: APP_DATA_FOLDER_PATH is /data
find "$_tmp/src" -maxdepth 1 -type f ! -name include.php -exec cp {} "$TACHYON_WWW/" \;

for _dir in "$TACHYON_WWW"/tachyon/v/*; do
	if [ "$(basename "$_dir")" != "$_new" ]; then
		rm -rf "$_dir"
	fi
done
EO_TACHYON_UPDATE
}

install_tachyon()
{
	install_php "$PHP_VER" "ctype curl dom fileinfo filter gd iconv intl mbstring pdo_sqlite pecl-APCu pecl-gnupg phar session simplexml sodium tidy xml zip zlib"
	install_nginx
	stage_pkg_install gnupg

	tell_status "installing tachyon $TACHYON_VERSION"
	install_tachyon_update
	stage_exec "$TACHYON_UPDATE" "$TACHYON_VERSION"
}

configure_nginx_server()
{
	# shellcheck disable=SC2089
	_NGINX_SERVER='
		server_name  tachyon;
		root   /usr/local/www;

		add_header X-Content-Type-Options "nosniff" always;
		add_header X-Robots-Tag "none" always;
		add_header X-Download-Options "noopen" always;
		add_header X-Permitted-Cross-Domain-Policies "none" always;
		add_header Referrer-Policy "no-referrer" always;
		fastcgi_hide_header X-Powered-By;

		location /tachyon/ {
			index  index.php;
			try_files $uri $uri/ /tachyon/index.php;
		}

		location ~ \.php(/|$) {
			fastcgi_split_path_info ^(.+\.php)(/.*)$;
			try_files $fastcgi_script_name =404;
			fastcgi_keep_conn on;
			include        /usr/local/etc/nginx/fastcgi_params;
			fastcgi_index  index.php;
			fastcgi_param  SCRIPT_FILENAME  $document_root$fastcgi_script_name;
			fastcgi_param  PATH_INFO        $fastcgi_path_info;
			fastcgi_param  HTTP_PROXY       "";
			# a first CalDAV/CardDAV sync of a large account runs past 60s
			fastcgi_read_timeout 600;
			fastcgi_pass   php;
		}
'
	# shellcheck disable=SC2090
	export _NGINX_SERVER
	configure_nginx_server_d tachyon
}

set_data_path()
{
	store_config "$STAGE_MNT$TACHYON_WWW/include.php" "overwrite" <<'EO_INCLUDE'
<?php
define('APP_DATA_FOLDER_PATH', '/data/');
EO_INCLUDE
}

# Tachyon upgrades a SnappyMail data dir in place. SALT.php keys the stored
# credentials, so it must travel with _data_.
import_snappymail_data()
{
	local _tachyon_data _snappy_data
	_tachyon_data="$(get_jail_data tachyon)"
	_snappy_data="$(get_jail_data snappymail)"

	if [ -d "$_tachyon_data/_data_" ] || [ ! -d "$_snappy_data/_data_" ]; then
		return
	fi

	tell_status "importing snappymail data"
	cp -Rp "$_snappy_data/_data_" "$_tachyon_data/"
	if [ -f "$_snappy_data/SALT.php" ]; then
		cp -p "$_snappy_data/SALT.php" "$_tachyon_data/"
	fi
}

install_default_json()
{
	store_config "$(get_jail_data tachyon)/_data_/_default_/domains/default.json" <<EO_JSON
{
    "name": "*",
    "IMAP": {
        "host": "dovecot",
        "port": 143,
        "type": 0,
        "timeout": 300,
        "shortLogin": false,
        "sasl": [
            "LOGIN",
            "PLAIN"
        ],
        "ssl": {
            "verify_peer": false,
            "verify_peer_name": false,
            "allow_self_signed": true,
            "SNI_enabled": true,
            "disable_compression": true,
            "security_level": 1
        },
        "disable_list_status": false,
        "disable_metadata": false,
        "disable_move": false,
        "disable_sort": false,
        "disable_thread": false,
        "use_expunge_all_on_delete": false,
        "fast_simple_search": true,
        "force_select": false,
        "message_all_headers": false,
        "message_list_limit": 0,
        "search_filter": ""
    },
    "SMTP": {
        "host": "haraka",
        "port": 465,
        "type": 1,
        "timeout": 60,
        "shortLogin": false,
        "sasl": [
            "SCRAM-SHA3-512",
            "SCRAM-SHA-512",
            "SCRAM-SHA-256",
            "SCRAM-SHA-1",
            "PLAIN",
            "LOGIN"
        ],
        "ssl": {
            "verify_peer": false,
            "verify_peer_name": false,
            "allow_self_signed": true,
            "SNI_enabled": true,
            "disable_compression": true,
            "security_level": 1
        },
        "useAuth": true,
        "setSender": true,
        "usePhpMail": false
    },
    "Sieve": {
        "host": "dovecot",
        "port": 4190,
        "type": 0,
        "timeout": 10,
        "shortLogin": false,
        "sasl": [
            "PLAIN",
            "LOGIN"
        ],
        "ssl": {
            "verify_peer": false,
            "verify_peer_name": false,
            "allow_self_signed": false,
            "SNI_enabled": true,
            "disable_compression": true,
            "security_level": 1
        },
        "enabled": true
    },
    "whiteList": ""
}
EO_JSON
}

configure_tachyon()
{
	configure_php tachyon
	configure_nginx tachyon
	configure_nginx_server

	set_data_path
	import_snappymail_data
	install_default_json

	chown -R 80:80 "$(get_jail_data tachyon)/"
}

start_tachyon()
{
	start_php_fpm
	start_nginx
}

test_tachyon()
{
	test_nginx
	test_php_fpm

	tell_status "testing tachyon responds"
	# the first request also runs Tachyon's setup, populating /data
	if ! fetch -q -o - "http://$(get_jail_ip4 stage)/tachyon/" | grep -q 'tachyon/v/'; then
		fatal_err "tachyon did not serve its login page"
	fi
	echo "it worked"
}

base_snapshot_exists || exit
create_staged_fs tachyon
start_staged_jail tachyon
install_tachyon
configure_tachyon
start_tachyon
test_tachyon
promote_staged_jail tachyon
