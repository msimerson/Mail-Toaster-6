#!/usr/bin/env bats
# Functional tests for provision/tachyon.sh

setup() {
  load helper

  export STAGE_MNT="$BATS_TEST_TMPDIR/stage"
  export ZFS_DATA_MNT="$BATS_TEST_TMPDIR/data"
  unset TACHYON_VERSION

  mkdir -p "$STAGE_MNT/tmp" "$ZFS_DATA_MNT/tachyon"

  provision_fns tachyon

  store_exec() { mkdir -p "$(dirname "$1")"; cat - > "$1"; chmod 755 "$1"; }

  WWW="$STAGE_MNT/usr/local/www/tachyon"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat > "$BATS_TEST_TMPDIR/bin/fetch" <<'EO_FETCH'
#!/bin/sh
echo "$3" >> "$BATS_TEST_TMPDIR/fetched"
if [ ! -f "$BATS_TEST_TMPDIR/tachyon.tar.gz" ]; then exit 1; fi
cp "$BATS_TEST_TMPDIR/tachyon.tar.gz" "$2"
EO_FETCH
  chmod 755 "$BATS_TEST_TMPDIR/bin/fetch"
}

make_release_tarball() {
  local _src="$BATS_TEST_TMPDIR/release-$1"
  mkdir -p "$_src/tachyon/v/$1" "$_src/data"
  printf "<?php\n\tdefine('APP_VERSION', '%s');\n" "$1" > "$_src/index.php"
  echo "<?php" > "$_src/_include.php"
  echo "<?php" > "$_src/tachyon/v/$1/include.php"
  echo "deny" > "$_src/data/.htaccess"
  echo "$1" > "$_src/data/VERSION"
  tar -cz -C "$_src" -f "$BATS_TEST_TMPDIR/tachyon.tar.gz" .
}

install_release() {
  make_release_tarball "$1"
  run_update
  rm "$BATS_TEST_TMPDIR/tachyon.tar.gz" "$BATS_TEST_TMPDIR/fetched"
}

run_update() {
  install_tachyon_update
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" TACHYON_WWW="$WWW" TMPDIR="$BATS_TEST_TMPDIR" \
    sh "$STAGE_MNT$TACHYON_UPDATE" "$@"
}

@test "install_tachyon installs the release with tachyon-update.sh" {
  stage_exec() { echo "$*" > "$BATS_TEST_TMPDIR/stage_exec"; }

  install_tachyon

  [ -x "$STAGE_MNT/usr/local/sbin/tachyon-update.sh" ]
  run cat "$BATS_TEST_TMPDIR/stage_exec"
  assert_output "/usr/local/sbin/tachyon-update.sh latest"
}

@test "tachyon-update.sh fetches the latest release by default" {
  make_release_tarball 9.9.9

  run_update

  assert_success
  run cat "$BATS_TEST_TMPDIR/fetched"
  assert_output "https://github.com/kimusan/Tachyon/releases/latest/download/tachyon-latest.tar.gz"
}

@test "tachyon-update.sh fetches a pinned version" {
  make_release_tarball 4.3.1

  run_update 4.3.1

  assert_success
  run cat "$BATS_TEST_TMPDIR/fetched"
  assert_output "https://github.com/kimusan/Tachyon/releases/download/v4.3.1/tachyon-4.3.1.tar.gz"
}

@test "tachyon-update.sh unpacks the release into the web root" {
  make_release_tarball 9.9.9

  run_update

  assert_success
  assert_output --partial "installing tachyon 9.9.9"
  [ -f "$WWW/index.php" ]
  [ -f "$WWW/_include.php" ]
  [ -f "$WWW/tachyon/v/9.9.9/include.php" ]
  [ ! -e "$WWW/data" ]
  run find "$BATS_TEST_TMPDIR" -maxdepth 1 -name 'tachyon-update.*'
  assert_output ""
}

@test "tachyon-update.sh replaces the installed version and keeps include.php" {
  install_release 9.9.8
  echo "<?php define('APP_DATA_FOLDER_PATH', '/data/');" > "$WWW/include.php"
  make_release_tarball 9.9.9

  run_update

  assert_success
  [ -d "$WWW/tachyon/v/9.9.9" ]
  [ ! -e "$WWW/tachyon/v/9.9.8" ]
  run cat "$WWW/index.php"
  assert_output --partial "'9.9.9'"
  run cat "$WWW/include.php"
  assert_output --partial "'/data/'"
}

@test "tachyon-update.sh leaves a current install alone" {
  install_release 9.9.9
  touch "$WWW/tachyon/v/9.9.9/marker"
  make_release_tarball 9.9.9

  run_update

  assert_success
  assert_output "tachyon 9.9.9 is current"
  [ -f "$WWW/tachyon/v/9.9.9/marker" ]
}

@test "tachyon-update.sh aborts and keeps the install when the download fails" {
  install_release 9.9.8

  run_update

  assert_failure
  [ -d "$WWW/tachyon/v/9.9.8" ]
  run cat "$WWW/index.php"
  assert_output --partial "'9.9.8'"
}

@test "tachyon-update.sh rejects a release without its version directory" {
  make_release_tarball 9.9.9
  echo "9.9.7" > "$BATS_TEST_TMPDIR/release-9.9.9/data/VERSION"
  tar -cz -C "$BATS_TEST_TMPDIR/release-9.9.9" -f "$BATS_TEST_TMPDIR/tachyon.tar.gz" .

  run_update

  assert_failure
  assert_output --partial "no tachyon/v/9.9.7"
  [ ! -e "$WWW/index.php" ]
}

@test "set_data_path points Tachyon at the persistent /data" {
  set_data_path

  run cat "$STAGE_MNT/usr/local/www/tachyon/include.php"
  assert_output --partial "define('APP_DATA_FOLDER_PATH', '/data/');"
}

@test "import_snappymail_data copies _data_ and SALT.php, not jail config" {
  local _snappy="$ZFS_DATA_MNT/snappymail"
  mkdir -p "$_snappy/_data_/_default_/configs" "$_snappy/etc/nginx/server.d"
  echo "admin_login = x" > "$_snappy/_data_/_default_/configs/application.ini"
  echo "<?php //salt" > "$_snappy/SALT.php"
  echo "server {}" > "$_snappy/etc/nginx/server.d/snappymail.conf"

  import_snappymail_data

  run cat "$ZFS_DATA_MNT/tachyon/_data_/_default_/configs/application.ini"
  assert_output "admin_login = x"
  run cat "$ZFS_DATA_MNT/tachyon/SALT.php"
  assert_output "<?php //salt"
  [ ! -e "$ZFS_DATA_MNT/tachyon/etc/nginx/server.d/snappymail.conf" ]
}

@test "import_snappymail_data leaves existing tachyon data alone" {
  mkdir -p "$ZFS_DATA_MNT/snappymail/_data_" "$ZFS_DATA_MNT/tachyon/_data_"
  echo "snappy" > "$ZFS_DATA_MNT/snappymail/SALT.php"
  echo "tachyon" > "$ZFS_DATA_MNT/tachyon/SALT.php"

  import_snappymail_data

  run cat "$ZFS_DATA_MNT/tachyon/SALT.php"
  assert_output "tachyon"
}

@test "import_snappymail_data is a no-op without snappymail" {
  run import_snappymail_data

  assert_success
  [ ! -e "$ZFS_DATA_MNT/tachyon/_data_" ]
}

@test "install_default_json points at dovecot and haraka" {
  install_default_json

  run cat "$ZFS_DATA_MNT/tachyon/_data_/_default_/domains/default.json"
  assert_output --partial '"host": "dovecot"'
  assert_output --partial '"host": "haraka"'
}

@test "install_default_json keeps an admin-edited domain" {
  local _json="$ZFS_DATA_MNT/tachyon/_data_/_default_/domains/default.json"
  mkdir -p "$(dirname "$_json")"
  echo '{"name": "edited"}' > "$_json"

  install_default_json

  run cat "$_json"
  assert_output '{"name": "edited"}'
}

@test "test_tachyon passes when the login page loads" {
  fetch() { echo '<script src="/tachyon/tachyon/v/4.3.1/static/js/boot.js">'; }

  run test_tachyon

  assert_success
}

@test "test_tachyon fails when the login page does not load" {
  fetch() { echo '[105] Missing tachyon'; }
  fatal_err() { echo "FATAL: $1"; exit 1; }

  run test_tachyon

  assert_failure
  assert_output --partial "did not serve its login page"
}

@test "configure_nginx_server routes /tachyon/ to PHP with PATH_INFO" {
  configure_nginx_server_d() { echo "$_NGINX_SERVER" > "$STAGE_MNT/nginx.conf"; }

  configure_nginx_server

  run cat "$STAGE_MNT/nginx.conf"
  assert_output --partial "root   /usr/local/www;"
  assert_output --partial "location /tachyon/ {"
  assert_output --partial 'PATH_INFO        $fastcgi_path_info'
}
