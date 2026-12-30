#!/usr/bin/env bats
# Functional tests for provision/host.sh
#
# configure_pf_conf writes /etc/pf.conf, so setup extracts the function
# definitions and each test calls it with store_config caught in $BATS_TEST_TMPDIR.

setup() {
  load helper

  export PUBLIC_NIC="vtnet0"
  export JAIL_NET_PREFIX="172.16.15"
  export JAIL_NET_MASK="/19"
  export JAIL_NET6="fd7a:e5cd:1fc1:c597:dead:beef:cafe"

  PF_CONF="$BATS_TEST_TMPDIR/pf.conf"

  provision_fns host update_host

  # configure_pf_conf names /etc/pf.conf; catch it before it reaches the host
  store_config() { cat - > "$PF_CONF"; }
  # the stub reports and returns; a real one exits, so stop here either way
  fatal_err()    { echo "FATAL: $*"; exit 1; }
  sleep()        { echo "SLEPT $*"; }
  # the NIC holds PUBLIC_IP6 unless a test says otherwise
  ifconfig()     { printf '\tinet6 %s prefixlen 64\n' "$PUBLIC_IP6"; }
}

# get_public_ip4/6 return early when the address is already set, as the real
# ones do for a PUBLIC_IP4 configured in mail-toaster.conf
host_has() {
  export PUBLIC_IP4="$1" PUBLIC_IP6="$2"
  get_public_ip4() { :; }
  get_public_ip6() { :; }
}

# each get_public_ip* resolves its own family's default route into PUBLIC_NIC,
# so the last one called used to decide ext_if for both
@test "configure_pf_conf - each family NATs on its own interface" {
  export PUBLIC_IP4="203.0.113.7" PUBLIC_IP6="2001:db8::1"
  get_public_ip4() { export PUBLIC_NIC="em0"; }
  get_public_ip6() { export PUBLIC_NIC="gif0"; }

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line 'ext_if="em0"'
  assert_line 'ext_if6="gif0"'
}

# scoping the rule to an interface let ssh over a v6 tunnel escape the limit.
# It matches every interface now, so the jail network is excluded by source.
@test "configure_pf_conf - ssh is rate limited on every interface" {
  export PUBLIC_IP4="203.0.113.7" PUBLIC_IP6="2001:db8::1"
  get_public_ip4() { export PUBLIC_NIC="em0"; }
  get_public_ip6() { export PUBLIC_NIC="gif0"; }

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line --partial 'pass in quick proto tcp from ! <ssh_exempt> to port ssh'
  refute_line --partial 'on $ext_if proto tcp to port ssh'
  refute_line --partial 'on $ext_ifs proto tcp to port ssh'
}

@test "configure_pf_conf - jail and loopback sources are exempt from the ssh limit" {
  host_has "203.0.113.7" "2001:db8::1"

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line 'table <ssh_exempt> { $jail_ip4, $jail_ip6, 127.0.0.0/8, ::1 } persist'
}

@test "configure_pf_conf - one interface is not listed twice" {
  export PUBLIC_IP4="203.0.113.7" PUBLIC_IP6="2001:db8::1"
  get_public_ip4() { export PUBLIC_NIC="em0"; }
  get_public_ip6() { export PUBLIC_NIC="em0"; }

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line 'ext_ifs="{ em0 }"'
}

@test "configure_pf_conf - a single family host NATs both rules on its one interface" {
  export PUBLIC_IP4="" PUBLIC_IP6="2001:db8::1"
  get_public_ip4() { export PUBLIC_NIC="gif0"; }
  get_public_ip6() { export PUBLIC_NIC="gif0"; }

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line 'ext_if="gif0"'
  assert_line 'ext_if6="gif0"'
}

@test "configure_pf_conf - a dual stack host NATs and tables both families" {
  host_has "203.0.113.7" "2001:db8::1"

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line 'table <ext_ip>  { $ext_ip4, $ext_ip6 } persist'
  assert_line 'table <ext_ip4> { $ext_ip4 } persist'
  assert_line 'table <ext_ip6> { $ext_ip6 } persist'
  assert_line 'nat on $ext_if  inet  from $jail_ip4 to any -> ($ext_if)'
  assert_line 'nat on $ext_if6 inet6 from $jail_ip6 to any -> <ext_ip6>'
}

# an empty macro inside { } expands to an empty table, which pf accepts. A
# dangling comma in the <ext_ip> list does not parse, so only that list varies.
@test "configure_pf_conf - an IPv4 only host omits IPv6 from the ext_ip list" {
  host_has "203.0.113.7" ""

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line 'table <ext_ip>  { $ext_ip4 } persist'
  refute_line --regexp '^table <ext_ip> .*,'
}

@test "configure_pf_conf - an IPv6 only host omits IPv4 from the ext_ip list" {
  host_has "" "2001:db8::1"

  configure_pf_conf > /dev/null

  run cat "$PF_CONF"
  assert_line 'table <ext_ip>  { $ext_ip6 } persist'
  refute_line --regexp '^table <ext_ip> .*,'
}

@test "configure_pf_conf - the per-family tables and NAT rules never vary" {
  local _case
  for _case in "203.0.113.7 2001:db8::1" "203.0.113.7 " " 2001:db8::1"; do
    # shellcheck disable=SC2086
    host_has $_case
    configure_pf_conf > /dev/null

    run cat "$PF_CONF"
    assert_line 'table <ext_ip4> { $ext_ip4 } persist'
    assert_line 'table <ext_ip6> { $ext_ip6 } persist'
    assert_line 'nat on $ext_if  inet  from $jail_ip4 to any -> ($ext_if)'
    assert_line 'nat on $ext_if6 inet6 from $jail_ip6 to any -> <ext_ip6>'
  done
}

@test "configure_pf_conf - a host with neither family is an error, not a broken pf.conf" {
  host_has "" ""

  run configure_pf_conf
  assert_failure
  assert_output --partial "no public IPv4 or IPv6"
}

@test "configure_pf_conf - without a public NIC it stops before writing" {
  export PUBLIC_NIC=""
  host_has "203.0.113.7" "2001:db8::1"

  run configure_pf_conf
  assert_failure
  assert_output --partial "PUBLIC_NIC unset"
}

# ipinfo.io publishes no AAAA, so on an IPv6 only host every one of these
# lookups fails. Under set -e an unguarded assignment took the host build with it.
nic_has_ip6() {
  ifconfig() {
    echo "vtnet0: flags=1008843<UP,BROADCAST,RUNNING,SIMPLEX,MULTICAST,LOWER_UP> metric 0 mtu 1500"
    echo "	inet6 fe80::a236:9fff:fe6b:a978%vtnet0 prefixlen 64 scopeid 0x1"
    echo "	inet6 2001:db8::12 prefixlen 64"
    echo "	inet6 2001:db8::17 prefixlen 128"
  }
}

@test "configure_pf_conf - a PUBLIC_IP6 the NIC lacks is warned about with a pause" {
  host_has "203.0.113.7" "2001:db8::99"
  nic_has_ip6

  run configure_pf_conf
  assert_success
  assert_output --partial "WARNING: PUBLIC_IP6 2001:db8::99 is not assigned to vtnet0"
  assert_output --partial "SLEPT 5"

  run cat "$PF_CONF"
  assert_line 'ext_ip6="2001:db8::99"'
}

@test "configure_pf_conf - a PUBLIC_IP6 the NIC has passes without a pause" {
  host_has "203.0.113.7" "2001:db8::17"
  nic_has_ip6

  run configure_pf_conf
  assert_success
  refute_output --partial "WARNING"
  refute_output --partial "SLEPT"
}

@test "configure_pf_conf - a PUBLIC_IP6 that prefixes a NIC address is not assigned" {
  host_has "203.0.113.7" "2001:db8::1"
  nic_has_ip6

  run configure_pf_conf
  assert_output --partial "WARNING: PUBLIC_IP6 2001:db8::1 is not assigned"
}

@test "configure_pf_conf - an IPv4 only host does not look for PUBLIC_IP6" {
  host_has "203.0.113.7" ""
  ifconfig() { echo "IFCONFIG $*"; }

  run configure_pf_conf
  assert_success
  refute_output --partial "IFCONFIG"
  refute_output --partial "SLEPT"
}

@test "lookup_geo_defaults - a failed lookup is not fatal" {
  fetch() { return 1; }

  lookup_geo_defaults

  assert_equal "$_cc$_state$_city" ""
}

@test "lookup_geo_defaults - the values reach the caller" {
  fetch() { echo "US"; }

  lookup_geo_defaults
  assert_equal "$_cc" "US"
}

# openssl req rejects "/C=", so a subject built from a failed lookup produced no
# certificate at all
@test "configure_tls_certs - an unanswered lookup still yields a valid subject" {
  fetch() { return 1; }
  openssl() { echo "openssl $*"; }
  mkdir -p "$BATS_TEST_TMPDIR/ssl/private" "$BATS_TEST_TMPDIR/ssl/certs"

  run configure_tls_certs < /dev/null
  assert_output --partial "subject: /O=Mail Toaster/CN=$TOASTER_HOSTNAME"
  refute_output --partial "/C=/"
  refute_output --partial "/ST=/"
}

@test "configure_tls_certs - an answered lookup names the locality" {
  fetch() { echo "US"; }
  openssl() { echo "openssl $*"; }
  mkdir -p "$BATS_TEST_TMPDIR/ssl/private" "$BATS_TEST_TMPDIR/ssl/certs"

  run configure_tls_certs < /dev/null
  assert_output --partial "subject: /C=US/ST=US/L=US/O=Mail Toaster/CN=$TOASTER_HOSTNAME"
}

# a wildcard listener on the host swallows the jails' traffic whichever family
# it is bound to, and on an IPv6 only host it is the IPv6 one that matters
@test "check_global_listeners - both address families are inspected" {
  local _flags="$BATS_TEST_TMPDIR/sockstat.flags"
  sockstat() { echo "$*" > "$_flags"; }

  check_global_listeners > /dev/null

  run cat "$_flags"
  assert_output --partial "-4"
  assert_output --partial "-6"
}

# --- syslogd listens on the families the jails can send from ---

# sysrc -n answers from /etc/defaults/rc.conf for a variable /etc/rc.conf does
# not set, with or without -f, so rc_conf_get reads the file itself
@test "rc_conf_get - a variable the file does not set is empty" {
  echo 'sshd_enable="YES"' > "$BATS_TEST_TMPDIR/rc.conf"

  run rc_conf_get syslogd_flags "$BATS_TEST_TMPDIR/rc.conf"
  assert_output ""
}

@test "rc_conf_get - a set variable comes back unquoted" {
  echo 'syslogd_flags="-b 10.0.0.1 -cc"' > "$BATS_TEST_TMPDIR/rc.conf"

  run rc_conf_get syslogd_flags "$BATS_TEST_TMPDIR/rc.conf"
  assert_output "-b 10.0.0.1 -cc"
}

@test "rc_conf_get - an unquoted value comes back whole" {
  echo 'syslogd_flags=-ss' > "$BATS_TEST_TMPDIR/rc.conf"

  run rc_conf_get syslogd_flags "$BATS_TEST_TMPDIR/rc.conf"
  assert_output "-ss"
}

# rc.conf is sourced, so a second assignment is the one that takes effect
@test "rc_conf_get - the last assignment wins" {
  printf 'syslogd_flags="-a first"\nsyslogd_flags="-a second"\n' \
    > "$BATS_TEST_TMPDIR/rc.conf"

  run rc_conf_get syslogd_flags "$BATS_TEST_TMPDIR/rc.conf"
  assert_output "-a second"
}

@test "rc_conf_get - a missing file is empty, not an error" {
  run rc_conf_get syslogd_flags "$BATS_TEST_TMPDIR/absent.conf"
  assert_success
  assert_output ""
}

# a name that only appears as another variable's suffix is not a match
@test "rc_conf_get - the match is anchored to the whole name" {
  echo 'other_syslogd_flags="-vv"' > "$BATS_TEST_TMPDIR/rc.conf"

  run rc_conf_get syslogd_flags "$BATS_TEST_TMPDIR/rc.conf"
  assert_output ""
}

syslogd_flags() {
  service() { :; }
  rc_conf_get() { echo "${RC_CONF_CURRENT:-}"; }
  sysrc() { echo "$*" > "$BATS_TEST_TMPDIR/sysrc"; }

  rm -f "$BATS_TEST_TMPDIR/sysrc"
  # host.sh runs under set -e, which bats disables for a run command. The
  # subshell restores it, and contains an abort instead of ending the test.
  ( set -e; update_syslogd > "$BATS_TEST_TMPDIR/said" )
  cat "$BATS_TEST_TMPDIR/sysrc" 2>/dev/null
}

# a fresh host has no syslogd_flags of its own, only the base system default
@test "update_syslogd - a stock host gets our flags" {
  host_has "203.0.113.7" "2001:db8::1"

  run syslogd_flags
  assert_output --partial "-b $JAIL_NET_PREFIX.1"
  refute_output --partial "preserving"
}

# the -a rule already allowed the jail IPv6 range, but nothing ever bound it
@test "update_syslogd - binds IPv6 when the jails have it" {
  host_has "203.0.113.7" "2001:db8::1"

  run syslogd_flags
  assert_output --partial "-b $JAIL_NET_PREFIX.1"
  assert_output --partial "-b [$JAIL_NET6:1]"
  assert_output --partial "-a [$JAIL_NET6:0]/112:*"
}

@test "update_syslogd - binds IPv4 only when the jails have no IPv6" {
  host_has "203.0.113.7" ""

  run syslogd_flags
  assert_output --partial "-b $JAIL_NET_PREFIX.1"
  refute_output --partial "-b [$JAIL_NET6:1]"
}

# an allow rule for a range nothing can send from reads like working IPv6 syslog
@test "update_syslogd - allows only the families it binds" {
  host_has "203.0.113.7" ""

  run syslogd_flags
  assert_output --partial "-a $JAIL_NET_PREFIX.0$JAIL_NET_MASK:*"
  refute_output --partial "-a [$JAIL_NET6:0]/112:*"
}

# every host built by a previous version has flags already set, and the old
# guard returned on sight of them
@test "update_syslogd - upgrades flags a previous version generated" {
  host_has "203.0.113.7" "2001:db8::1"
  export RC_CONF_CURRENT="-b $JAIL_NET_PREFIX.1 -a $JAIL_NET_PREFIX.0$JAIL_NET_MASK:* -a [$JAIL_NET6:0]/112:* -cc"

  run syslogd_flags
  assert_output --partial "-b [$JAIL_NET6:1]"
}

@test "update_syslogd - upgrades the older /64 and /112 forms too" {
  host_has "203.0.113.7" "2001:db8::1"
  local _form
  for _form in "-a [$JAIL_NET6]/64:*" "-a [$JAIL_NET6]/112:*"; do
    export RC_CONF_CURRENT="-b $JAIL_NET_PREFIX.1 -a $JAIL_NET_PREFIX.0$JAIL_NET_MASK:* $_form -cc"
    run syslogd_flags
    assert_output --partial "-b [$JAIL_NET6:1]"
  done
}

@test "update_syslogd - leaves a customized value alone" {
  host_has "203.0.113.7" "2001:db8::1"
  export RC_CONF_CURRENT="-b 198.51.100.9 -a 10.0.0.0/8:* -vv"

  run syslogd_flags
  assert_output ""
}

@test "update_syslogd - writes nothing when the flags are already right" {
  host_has "203.0.113.7" "2001:db8::1"
  export RC_CONF_CURRENT="-b $JAIL_NET_PREFIX.1 -a $JAIL_NET_PREFIX.0$JAIL_NET_MASK:* -b [$JAIL_NET6:1] -a [$JAIL_NET6:0]/112:* -cc"

  run syslogd_flags
  assert_output ""
}

SSHGUARD_STOCK='FILES="/var/log/auth.log /var/log/maillog"'

@test "sshguard_drop_maillog - the port's default watches auth.log only" {
  printf 'THRESHOLD=30\n%s\n' "$SSHGUARD_STOCK" > "$BATS_TEST_TMPDIR/sshguard.conf"

  run sshguard_drop_maillog "$BATS_TEST_TMPDIR/sshguard.conf"
  assert_success

  run cat "$BATS_TEST_TMPDIR/sshguard.conf"
  assert_line 'FILES="/var/log/auth.log"'
  assert_line 'THRESHOLD=30'
}

@test "sshguard_drop_maillog - a customized FILES is preserved" {
  local _custom='FILES="/var/log/auth.log /var/log/maillog /var/log/nginx.log"'
  echo "$_custom" > "$BATS_TEST_TMPDIR/sshguard.conf"

  run sshguard_drop_maillog "$BATS_TEST_TMPDIR/sshguard.conf"
  assert_failure 1

  run cat "$BATS_TEST_TMPDIR/sshguard.conf"
  assert_output "$_custom"
}

@test "sshguard_drop_maillog - a missing sshguard.conf is unchanged, not an error message" {
  run sshguard_drop_maillog "$BATS_TEST_TMPDIR/absent.conf"
  assert_failure 1
  assert_output ""
}

sshguard_calls() {
  pkg() {
    if [ "$1" = info ]; then return "$SSHGUARD_INSTALLED"; fi
    echo "pkg $*"
  }
  sed_inplace() { :; }
  sysrc()       { echo "sysrc $*"; }
  sshguard_drop_maillog() { echo "drop_maillog"; return "$SSHGUARD_CHANGED"; }
  service() {
    if [ "$2" = status ]; then return "$SSHGUARD_RUNNING"; fi
    echo "service $*"
  }

  ( set -e; install_sshguard; echo "completed" )
}

@test "install_sshguard - a new install drops maillog before sshguard starts" {
  SSHGUARD_INSTALLED=1 SSHGUARD_CHANGED=0 SSHGUARD_RUNNING=1 run sshguard_calls
  assert_success
  assert_output --regexp 'drop_maillog.*service sshguard start.*completed'
}

@test "install_sshguard - a new install without the stock FILES still starts" {
  SSHGUARD_INSTALLED=1 SSHGUARD_CHANGED=1 SSHGUARD_RUNNING=1 run sshguard_calls
  assert_success
  assert_line "service sshguard start"
  assert_line "completed"
}

@test "install_sshguard - an existing install restarts when its config changed" {
  SSHGUARD_INSTALLED=0 SSHGUARD_CHANGED=0 SSHGUARD_RUNNING=0 run sshguard_calls
  assert_success
  assert_line "service sshguard restart"
}

@test "install_sshguard - an existing install is not restarted when nothing changed" {
  SSHGUARD_INSTALLED=0 SSHGUARD_CHANGED=1 SSHGUARD_RUNNING=0 run sshguard_calls
  assert_success
  assert_line "drop_maillog"
  refute_line --partial "service sshguard"
  assert_line "completed"
}

@test "install_sshguard - a stopped sshguard stays stopped" {
  SSHGUARD_INSTALLED=0 SSHGUARD_CHANGED=0 SSHGUARD_RUNNING=1 run sshguard_calls
  assert_success
  assert_line "drop_maillog"
  refute_line --partial "service sshguard"
  assert_line "completed"
}
