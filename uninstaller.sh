#!/data/data/com.termux/files/usr/bin/bash

# ============================================================
# ScriptCMS Localhost Manager
# Uninstaller
#
# Author: PetrCode13
# Platform: Android / Termux
# ============================================================

set -Eeuo pipefail

# ---------------- CONFIGURATION ----------------

APP_NAME="ScriptCMS Localhost Manager"

CMS_DIR="$HOME/ScriptCMS"

STATE_DIR="$HOME/.scriptcms-localhost-manager"
MANIFEST="$STATE_DIR/install.json"

BACKUP_DIR="$STATE_DIR/apache-backup"
APACHE_BACKUP="$BACKUP_DIR/httpd.conf"

APACHE_CONF="$PREFIX/etc/apache2/httpd.conf"
MANAGER_CONF="$PREFIX/etc/apache2/conf.d/scriptcms-manager.conf"

PACKAGES=(apache2 php php-apache git curl)

# ---------------- COLORS ----------------

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
RESET='\033[0m'

# ---------------- FUNCTIONS ----------------

info() {
    echo -e "${BLUE}[INFO]${RESET} $1"
}

success() {
    echo -e "${GREEN}[SUCCESS]${RESET} $1"
}

warning() {
    echo -e "${YELLOW}[WARNING]${RESET} $1"
}

error() {
    echo -e "${RED}[ERROR]${RESET} $1" >&2
    exit 1
}

step() {
    echo
    echo -e "${CYAN}=================================================="
    echo " $1"
    echo -e "==================================================${RESET}"
}

ask_yes_no() {
    local answer
    read -r -p "$1 [y/N]: " answer
    [[ "$answer" =~ ^[Yy]$ ]]
}

is_installed() {
    dpkg-query -W -f='${Status}' "$1" 2>/dev/null |
        grep -q '^install ok installed$'
}

was_installed_before() {
    local package="$1"

    grep -Fxq "$package=1" "$STATE_DIR/packages.before"
}

# ---------------- ENVIRONMENT CHECK ----------------

step "1/6 - ENVIRONMENT CHECK"

if [ -z "${PREFIX:-}" ] ||
   [ ! -x "$PREFIX/bin/pkg" ]; then
    error "This uninstaller must be executed inside Termux."
fi

if [ "$(id -u)" -eq 0 ]; then
    error "Do not run this uninstaller as root."
fi

# ---------------- INSTALLATION CHECK ----------------

step "2/6 - INSTALLATION DETECTION"

if [ ! -f "$MANIFEST" ]; then
    error "ScriptCMS Localhost Manager installation record was not found.

Expected location:
$MANIFEST

Nothing was changed."
fi

if [ ! -f "$STATE_DIR/packages.before" ]; then
    error "Package installation records are missing.

Cannot safely determine which packages belong to this installation."
fi

info "Installation record found."
info "CMS directory: $CMS_DIR"

# Verify that the backup exists before changing Apache.
if [ ! -f "$APACHE_BACKUP" ]; then

    if [ -f "$MANAGER_CONF" ]; then
        error "The original Apache configuration backup is missing.

Apache configuration will not be modified."
    fi

    warning "No Apache configuration backup was found."
fi

# ---------------- CONFIRMATION ----------------

echo
echo "This operation will:"
echo " - Stop Apache."
echo " - Remove ScriptCMS-specific Apache configuration."
echo " - Restore the original Apache configuration."
echo " - Optionally remove ScriptCMS files."
echo " - Optionally remove packages installed by this manager."
echo

if ! ask_yes_no "Continue with uninstallation?"; then
    info "Uninstallation cancelled."
    exit 0
fi

# ---------------- STOP APACHE ----------------

step "3/6 - STOPPING APACHE"

if pgrep -x httpd >/dev/null 2>&1; then

    info "Stopping Apache..."

    if ! apachectl stop; then
        warning "Apache could not be stopped normally."

        if pgrep -x httpd >/dev/null 2>&1; then
            warning "Apache is still running. No forced process termination will be performed."
        fi
    fi

    sleep 1

else
    info "Apache is already stopped."
fi

# ---------------- RESTORE APACHE ----------------

step "4/6 - RESTORING APACHE CONFIGURATION"

if [ -f "$APACHE_BACKUP" ]; then

    RESTORE_TEMP="$APACHE_CONF.scriptcms-restore"

    if cp -p "$APACHE_BACKUP" "$RESTORE_TEMP"; then

        mv -f "$RESTORE_TEMP" "$APACHE_CONF"

        success "Original Apache configuration restored."

    else

        rm -f "$RESTORE_TEMP"

        error "Failed to restore Apache configuration."
    fi

else
    warning "Apache backup unavailable. Existing configuration was not changed."
fi

# Remove only the configuration file created by this manager.
if [ -f "$MANAGER_CONF" ]; then
    rm -f "$MANAGER_CONF"
    success "ScriptCMS Apache configuration removed."
fi

# ---------------- REMOVE CMS ----------------

step "5/6 - CMS DATA MANAGEMENT"

if [ -d "$CMS_DIR" ]; then

    echo
    echo "ScriptCMS directory:"
    echo "$CMS_DIR"
    echo

    if ask_yes_no "Do you also want to delete ScriptCMS files?"; then

        echo
        warning "This operation permanently deletes the CMS directory."
        read -r -p "Type DELETE to confirm: " CONFIRM_DELETE

        if [ "$CONFIRM_DELETE" = "DELETE" ]; then

            if [ "$CMS_DIR" != "$HOME/ScriptCMS" ] ||
               [ "$CMS_DIR" = "/" ]; then
                error "CMS directory safety verification failed."
            fi

            rm -rf -- "$CMS_DIR"

            success "ScriptCMS files deleted."

        else
            warning "CMS deletion cancelled."
        fi

    else

        success "ScriptCMS files preserved."

    fi

else
    info "ScriptCMS directory does not exist."
fi

# ---------------- PACKAGE REMOVAL ----------------

step "6/6 - PACKAGE MANAGEMENT"

echo
echo "The following packages were originally installed:"
echo

REMOVE_PACKAGES=()

for PACKAGE in "${PACKAGES[@]}"; do

    if ! is_installed "$PACKAGE"; then

        echo " [NOT INSTALLED] $PACKAGE"

    elif was_installed_before "$PACKAGE"; then

        echo " [PRE-EXISTING]   $PACKAGE"

    else

        echo " [INSTALLED BY MANAGER] $PACKAGE"
        REMOVE_PACKAGES+=("$PACKAGE")

    fi

done

echo
warning "Package removal is optional."
warning "Only packages installed by ScriptCMS Localhost Manager will be selected."
warning "Other dependencies will not be automatically removed."

if [ "${#REMOVE_PACKAGES[@]}" -gt 0 ]; then

    echo

    if ask_yes_no "Remove packages installed by ScriptCMS Localhost Manager?"; then

        info "Removing selected packages..."

        if pkg uninstall -y "${REMOVE_PACKAGES[@]}"; then
            success "Selected packages removed."
        else
            warning "Some packages could not be removed."
            warning "Installation records will be preserved."
            exit 1
        fi

    else

        info "Installed packages were preserved."

    fi

else

    info "No manager-installed packages need removal."

fi

# ---------------- CLEANUP ----------------

echo

info "Removing ScriptCMS Localhost Manager records..."

rm -rf -- "$STATE_DIR"

success "Installation records removed."

# ---------------- FINISH ----------------

echo
echo -e "${GREEN}"
echo "=================================================="
echo "       SCRIPTCMS UNINSTALLATION COMPLETED"
echo "=================================================="
echo -e "${RESET}"

echo "Apache: Stopped"
echo "Apache configuration: Restored"
echo "Manager configuration: Removed"

if [ -d "$CMS_DIR" ]; then
    echo "CMS data: Preserved"
else
    echo "CMS data: Removed or not present"
fi

echo
success "ScriptCMS Localhost Manager has been uninstalled."
echo
