#!/bin/sh

# bump version when a change in mail toaster effects provision scripts
mt6_version() { echo "20260403"; }

tell_status() { echo; echo "   ***   $1   ***"; echo; }

mt6_version_check()
{
	if [ "$(uname)" != 'FreeBSD' ]; then return; fi

	if [ -d ".git" ]; then echo "v: $(mt6_version)"; return; fi

	local _github
	_github=$(fetch -o - -q "$TOASTER_SRC_URL/include/util.sh" | grep '^mt6_version(' | cut -f2 -d'"')
	if [ -z "$_github" ]; then
		echo "v: <failed lookup>"
		return
	else
		echo "v: $_github"
	fi

	local _this
	_this="$(mt6_version)"
	if [ -n "$_this" ] && [ "$_this" -lt "$_github" ]; then
		echo "NOTICE: updating mail-toaster.sh"
		mt6-update
	fi
}

dec_to_hex() { printf '%04x\n' "$1"; }

# BSD and GNU stat disagree on both the flag and the format specifier. Toasters
# run on FreeBSD; the test suite runs on Linux.
_file_mode()
{
	case "$(uname)" in
		Linux*) stat -c "%a" "$1" ;;
		*)      stat -f "%OLp" "$1" ;;
	esac
}

# A jail's root owns what is under its jail and data mounts, and the host
# resolves a symlink there against its own root: a write or a copy through
# one reaches a host file, or another jail's.
path_stays_in_jail()
{
	local _mnt _rel _root _real
	for _mnt in "$ZFS_DATA_MNT" "$ZFS_JAIL_MNT"; do
		if [ -z "$_mnt" ]; then continue; fi
		case "$1" in "$_mnt"/*/*) ;; *) continue ;; esac

		_rel=${1#"$_mnt"/}
		_root="$_mnt/${_rel%%/*}"
		if [ ! -d "$_root" ]; then return 0; fi
		if ! _root=$(realpath "$_root"); then return 1; fi

		_real=$1
		while [ ! -e "$_real" ] && [ ! -L "$_real" ]; do _real=$(dirname "$_real"); done
		if ! _real=$(realpath "$_real" 2>/dev/null); then return 1; fi

		case "$_real/" in "$_root"/*) return 0 ;; esac
		return 1
	done
}

assure_path_in_jail()
{
	if path_stays_in_jail "$1"; then return; fi
	echo "ERROR: $1 leads out of its jail, refusing to touch it"
	exit 1
}

backup_config()
{
	if [ ! -f "$1" ]; then return; fi

	local _backup; _backup="$1.$(date +%Y.%m.%d)"
	if [ -f "$_backup" ]; then return; fi
	assure_path_in_jail "$1"
	assure_path_in_jail "$_backup"

	tell_status "backing up $1 to $_backup"
	cp -p "$1" "$_backup"
}

store_config()
{
	# $1 - path to config file, $2 - operation, STDIN is file contents
	local _operation=${2:-""}
	local _shadow="$1.mt6"
	assure_path_in_jail "$1"
	assure_path_in_jail "$_shadow"

	# "update" reinstalls over a config that still matches what we generated
	# last run, so an untouched file picks up template changes while an edited
	# one is left alone. Answer this before the shadow is replaced below, or the
	# question becomes "does it match what we are about to write", which is a
	# different and far less useful one.
	local _pristine=""
	if [ -f "$1" ] && [ -f "$_shadow" ] && cmp -s "$1" "$_shadow"; then
		_pristine=1
	fi

	if [ ! -d "$(dirname "$1")" ]; then
		tell_status "creating $(dirname "$1")"
		mkdir -p "$(dirname "$1")"
	fi

	# A redirect onto an existing file keeps that file's mode, so a shadow left
	# at 600 by an earlier run would install $1 at 600 too. Recreate it instead,
	# so the mode always derives from umask, as it does on a first run.
	rm -f "$_shadow"
	cat - > "$_shadow"

	if [ ! -f "$1" ] || [ "$_operation" = "overwrite" ]; then
		tell_status "installing $1"
		cp "$_shadow" "$1"
	elif [ "$_operation" = "append" ]; then
		# an appended file is our content plus something else, so it never looks
		# pristine. Excluded deliberately rather than by falling through.
		cat "$_shadow" >> "$1"
	elif [ "$_operation" = "update" ] && [ -n "$_pristine" ]; then
		backup_config "$1"
		tell_status "updating unmodified $1"
		cp "$_shadow" "$1"
	else
		tell_status "preserving $1"
	fi

	# The shadow duplicates $1 verbatim, secrets included, tighten it after
	# the copy above, which takes its mode from the shadow.
	chmod 600 "$_shadow"
}

store_exec()
{
	# $1 - path to file, STDIN is file contents
	if [ ! -d "$(dirname "$1")" ]; then
		tell_status "creating $(dirname "$1")"
		mkdir -p "$(dirname "$1")" || exit 1
	fi

	tell_status "installing $1"
	cat - > "$1" || exit 1
	chmod 755 "$1"
}

get_random_pass()
{
	local _pass_len=${1:-"14"}
	local _strength=${2:-"good"}

	# Password Entropy = log2(charset_len^pass_len)
	case "$_strength" in
		strong)
			# https://unix.stackexchange.com/questions/230673/how-to-generate-a-random-string
			# more entropy with 94 ASCII chars but special chars are often problematic
			LC_ALL=C tr -dc '[:graph:]' </dev/urandom 2>/dev/null | head -c "$_pass_len"
			;;
		safe)
			# good entropy, limited by 62 alpha-num characters (no symbols)
			LC_ALL=C tr -dc A-Za-z0-9 </dev/urandom 2>/dev/null | head -c "$_pass_len"
			;;
		*)
			# default, good, limited by base64 charset
			openssl rand -base64 "$((_pass_len + 4))" | head -c "$_pass_len"
			;;
	esac

	echo
}

freebsd_major()
{
	# with a root dir, report the target jail's version rather than the host's
	if [ -n "$1" ]; then
		chroot "$1" /bin/freebsd-version | cut -f1 -d.
	else
		/bin/freebsd-version | cut -f1 -d.
	fi
}

configure_pkg_latest()
{
	local _pkg_host="pkg.FreeBSD.org"

	if jail_is_running bsd_cache; then
		tell_status "switching pkg to bsd_cache"
		_pkg_host="pkg"
	fi

	local REPODIR="$1/usr/local/etc/pkg/repos"
	if [ -f "$REPODIR/FreeBSD.conf" ]; then return; fi

	local _repo_name="FreeBSD-ports"
	if [ "$(freebsd_major "$1")" -lt "15" ]; then _repo_name="FreeBSD"; fi

	local _extra=""
	if [ -n "$1" ]; then
		tell_status "disabling $_repo_name-kmods repository inside jail"
		_extra="
$_repo_name-kmods: { enabled: no }"
	fi

	tell_status "switching pkg from quarterly to latest"
	mkdir -p "$REPODIR"
	store_config "$REPODIR/FreeBSD.conf" "overwrite" <<EO_PKG
$_repo_name: {
  url: "pkg+http://$_pkg_host/\${ABI}/$TOASTER_PKG_BRANCH"
}$_extra
EO_PKG
}

# A jail cannot change the schg flags on base files, so pkg upgrade fails when it
# includes base packages. Only clones: some pkg versions refuse
# `--repository FreeBSD-base` when no repo is enabled, as in a new base.
disable_pkgbase_repo()
{
	local _repo_dir="$1/usr/local/etc/pkg/repos"
	if [ ! -f "$_repo_dir/FreeBSD-base.conf" ]; then return; fi

	tell_status "disabling FreeBSD-base repository inside jail"
	store_config "$_repo_dir/MT6_base.conf" "overwrite" <<EO_PKG_BASE
FreeBSD-base: { enabled: no }
EO_PKG_BASE
}

configure_pkg_extra()
{
	# pkg reads repos/*.conf alphabetically and a later file overrides an
	# earlier one, field by field. "_" sorts after the "." of MT6.conf, so this
	# file is read last and can disable the repos MT6 writes.
	local _conf="$1/usr/local/etc/pkg/repos/MT6_extra.conf"
	if [ -n "${TOASTER_PKG_EXTRA:-}" ]; then
		tell_status "adding extra pkg repository configuration"
		store_config "$_conf" "overwrite" <<EO_PKG_EXTRA
$TOASTER_PKG_EXTRA
EO_PKG_EXTRA
	elif [ -f "$_conf" ]; then
		tell_status "removing extra pkg repository configuration"
		rm -f "$_conf" "$_conf.mt6"
	fi
}

preserve_file()
{
	local _jail_name=$1
	local _file_path=$2

	local _active_cfg="$ZFS_JAIL_MNT/$_jail_name/$_file_path"
	local _stage_cfg="${STAGE_MNT}/$_file_path"

	if [ -f "$_active_cfg" ]; then
		assure_path_in_jail "$_active_cfg"
		assure_path_in_jail "$_stage_cfg"
		tell_status "preserving $_active_cfg"
		[ -d "$(dirname "$_stage_cfg")" ] || mkdir -p "$(dirname "$_stage_cfg")"
		cp -p "$_active_cfg" "$_stage_cfg" || return 1
		return
	fi

	if [ -d "$ZFS_JAIL_MNT/${_jail_name}.last" ]; then
		preserve_file "${_jail_name}.last" "$_file_path"
	fi
}

# Carry an admin's changes in $2, a directory of the running jail (or jail.last),
# to the stage. store_config then leaves a carried file alone.
#   shadow, file differs   carried
#   shadow, file equal     skipped: the default is regenerated from the template
#   no shadow              carried, unless the stage has it: the package's file wins
preserve_config_dir()
{
	local _jail_name=$1 _dir=$2
	local _src="" _j

	local _real _root
	for _j in "$_jail_name" "${_jail_name}.last"; do
		_real=$(cd "$ZFS_JAIL_MNT/$_j$_dir" 2>/dev/null && pwd -P) || continue
		_root=$(cd "$ZFS_JAIL_MNT/$_j" && pwd -P) || continue

		# a symlink in the jail must not pull in files from outside it
		case "$_real" in
			"$_root"/*) _src="$_real"; break ;;
			*) tell_status "ignoring $ZFS_JAIL_MNT/$_j$_dir, it resolves outside the jail" ;;
		esac
	done
	[ -n "$_src" ] || return 0

	find "$_src" -type f ! -name '*.mt6' | while IFS= read -r _f; do
		local _rel="${_f#"$_src"/}"
		local _dst="$STAGE_MNT$_dir/$_rel"

		if [ -f "$_f.mt6" ]; then
			cmp -s "$_f" "$_f.mt6" && continue
			tell_status "preserving edited $_dir/$_rel"
		elif [ -e "$_dst" ]; then
			continue
		else
			tell_status "preserving $_dir/$_rel"
		fi

		mkdir -p "$(dirname "$_dst")" || exit 1
		cp -p "$_f" "$_dst" || exit 1
	done || return 1
}

reverse_list()
{
	local _rev_list=""
	for _j in "$@"; do
		_rev_list="${_j} ${_rev_list}"
	done
	echo "$_rev_list"
}

# MT6 serves the same packages as the direct ports repo, from a catalog nginx
# may have cached hours earlier. pkg resolves shlib providers across every
# enabled repo at once, so leaving both on lets it pair a package from one
# catalog with providers from the other. Point pkg at exactly one catalog.
pkg_use_bsd_cache()
{
	local _root="$1"

	local _repo_dir="$_root/usr/local/etc/pkg/repos"
	if [ ! -d "$_repo_dir" ]; then mkdir -p "$_repo_dir"; fi

	local _repo_name="FreeBSD-ports"
	if [ "$(freebsd_major "$_root")" -lt "15" ]; then _repo_name="FreeBSD"; fi

	local _extra=""; [ -z "$1" ] || _extra="
$_repo_name-kmods: { enabled: no }"

	# overwrite: base.sh seeds this file with configure_pkg_latest, so a
	# preserving write leaves the direct repo enabled and says nothing
	store_config "$_repo_dir/FreeBSD.conf" "overwrite" <<EO_PKG_CONF
$_repo_name: { enabled: no }$_extra
EO_PKG_CONF

	store_config "$_repo_dir/MT6.conf" "overwrite" <<EO_PKG_MT6
MT6: {
	url: "http://pkg/\${ABI}/$TOASTER_PKG_BRANCH",
	enabled: yes
}
EO_PKG_MT6

	# cache pkg audit vulnerability db
	sed_inplace \
		-e '/^#VULNXML_SITE/ s/^#//' \
		-e '/^VULNXML_SITE/ s/vuxml.freebsd.org/vulnxml/' \
		"$_root/usr/local/etc/pkg.conf"

	sed_inplace -e '/^ServerName/ s/update.FreeBSD.org/freebsd-update/' \
		"$_root/etc/freebsd-update.conf"
}

enable_bsd_cache()
{
	if ! jail_is_running bsd_cache; then return; fi
	if ! jail_is_running dns; then return; fi

	# assure services are available
	sockstat -4 -6 -p 80 -q -j bsd_cache | grep -q . || return
	sockstat -4 -6 -p 53 -q -j dns | grep -q . || return

	tell_status "enabling bsd_cache"

	store_config "$STAGE_MNT/etc/resolv.conf" "overwrite" <<EO_RESOLV
nameserver $(get_jail_ip4 dns)
nameserver $(get_jail_ip6 dns)
EO_RESOLV

	pkg_use_bsd_cache "$STAGE_MNT"
}
