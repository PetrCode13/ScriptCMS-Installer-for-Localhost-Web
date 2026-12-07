#!/data/data/com.termux/files/usr/bin/bash

# ============================================================
# ScriptCMS Localhost Manager
# Installer
#
# Author: PetrCode13
# Repository: https://github.com/PetrCode13/Script-CMS
# Platform: Android / Termux
# ============================================================

set -Eeuo pipefail

# ---------------- CONFIGURATION ----------------

APP_NAME="ScriptCMS Localhost Manager"
APP_VERSION="1.0.0"

REPOSITORY="https://github.com/PetrCode13/Script-CMS.git"
CMS_DIR="$HOME/ScriptCMS"

STATE_DIR="$HOME/.scriptcms-localhost-manager"
MANIFEST="$STATE_DIR/install.json"
BACKUP_DIR="$STATE_DIR/apache-backup"

APACHE_CONF="$PREFIX/etc/apache2/httpd.conf"
APACHE_CONF_DIR="$PREFIX/etc/apache2/conf.d"
MANAGER_CONF="$APACHE_CONF_DIR/scriptcms-manager.conf"

PORT="8080"
BASE_URL="http://127.0.0.1:$PORT"
INSTALL_URL="$BASE_URL/install"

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

# ---------------- ERROR HANDLING ----------------

trap 'error "Installation failed at line $LINENO. Check the error above."' ERR

# ---------------- ENVIRONMENT CHECK ----------------

step "1/8 - ENVIRONMENT CHECK"

if [ -z "${PREFIX:-}" ] ||
   [ ! -x "$PREFIX/bin/pkg" ]; then
    error "This installer must be executed inside Termux."
fi

if [ "$(id -u)" -eq 0 ]; then
    error "Do not run this installer as root."
fi

info "Architecture: $(uname -m)"
info "Android environment: Termux"
info "Home directory: $HOME"
info "Installation directory: $CMS_DIR"

# ---------------- EXISTING INSTALLATION CHECK ----------------

step "2/8 - INSTALLATION CHECK"

if [ -f "$MANIFEST" ]; then
    error "A previous ScriptCMS Manager installation was detected.

Run uninstall.sh first, or inspect:
$MANIFEST"
fi

if [ -e "$STATE_DIR" ]; then
    error "The manager state directory already exists.

Please inspect or rename:
$STATE_DIR"
fi

if [ -e "$CMS_DIR" ]; then

    if [ ! -d "$CMS_DIR/.git" ]; then
        error "The CMS directory already exists and is not a Git repository.

Directory: $CMS_DIR"
    fi

    CURRENT_REMOTE="$(git -C "$CMS_DIR" remote get-url origin)"

    if [ "$CURRENT_REMOTE" != "$REPOSITORY" ]; then
        error "The existing Git repository does not match ScriptCMS."
    fi

    warning "An existing ScriptCMS repository was detected."
    warning "Local changes and files will be preserved."

    CMS_PREEXISTING="1"

else
    CMS_PREEXISTING="0"
fi

# ---------------- CREATE MANAGER STATE ----------------

step "3/8 - INSTALLATION RECORD"

mkdir -p "$STATE_DIR" "$BACKUP_DIR"

# Record which packages existed before installation.
for PACKAGE in "${PACKAGES[@]}"; do

    if is_installed "$PACKAGE"; then
        printf '%s=1\n' "$PACKAGE" >> "$STATE_DIR/packages.before"
    else
        printf '%s=0\n' "$PACKAGE" >> "$STATE_DIR/packages.before"
    fi

done

# Create a simple JSON installation manifest.
cat > "$MANIFEST" <<EOF
{
  "manager": "$APP_NAME",
  "version": "$APP_VERSION",
  "repository": "$REPOSITORY",
  "cms_directory": "$CMS_DIR",
  "port": $PORT,
  "cms_preexisting": $CMS_PREEXISTING,
  "apache_config_backup": "$BACKUP_DIR/httpd.conf",
  "manager_config": "$MANAGER_CONF",
  "created_at": "$(date -Iseconds)"
}
EOF

success "Installation manifest created."

# ---------------- PACKAGE INSTALLATION ----------------

step "4/8 - PACKAGE INSTALLATION"

info "Updating Termux package repositories..."

pkg update -y

for PACKAGE in "${PACKAGES[@]}"; do

    if is_installed "$PACKAGE"; then
        success "$PACKAGE is already installed."
    else
        info "Installing $PACKAGE..."
        pkg install -y "$PACKAGE"
    fi

done

command -v git >/dev/null 2>&1 ||
    error "Git is unavailable."

command -v php >/dev/null 2>&1 ||
    error "PHP is unavailable."

command -v apachectl >/dev/null 2>&1 ||
    error "Apache control utility is unavailable."

# ---------------- CMS DOWNLOAD ----------------

step "5/8 - SCRIPTCMS DOWNLOAD"

if [ "$CMS_PREEXISTING" = "0" ]; then

    info "Cloning ScriptCMS from GitHub..."

    git clone --depth 1 "$REPOSITORY" "$CMS_DIR"

    success "ScriptCMS cloned successfully."

else

    info "Preserving the existing ScriptCMS repository."

fi

[ -f "$CMS_DIR/index.php" ] ||
    error "ScriptCMS index.php was not found."

[ -d "$CMS_DIR/install" ] ||
    error "ScriptCMS installer directory was not found."

# Verify repository identity.
CURRENT_REMOTE="$(git -C "$CMS_DIR" remote get-url origin)"

[ "$CURRENT_REMOTE" = "$REPOSITORY" ] ||
    error "Repository verification failed."

# ---------------- PERMISSIONS ----------------

step "6/8 - FILE PERMISSIONS"

# Do not use chmod 777.
# Keep the files owned by the Termux user.

chmod -R u+rwX "$CMS_DIR"

success "CMS permissions configured."

# ---------------- APACHE CONFIGURATION ----------------

step "7/8 - APACHE CONFIGURATION"

[ -f "$APACHE_CONF" ] ||
    error "Apache configuration file was not found."

[ -f "$PREFIX/libexec/apache2/libphp.so" ] ||
    error "PHP Apache module was not found."

[ -f "$PREFIX/libexec/apache2/mod_mpm_prefork.so" ] ||
    error "Apache prefork module was not found."

mkdir -p "$APACHE_CONF_DIR"

# Back up the original configuration.
cp -p "$APACHE_CONF" "$BACKUP_DIR/httpd.conf"

success "Original Apache configuration backed up."

# Disable incompatible threaded MPM modules.
sed -i -E \
    '/^[[:space:]]*LoadModule[[:space:]]+mpm_(worker|event)_module/s/^/# ScriptCMS disabled: /' \
    "$APACHE_CONF"

# Enable prefork MPM.
if grep -qE '^[[:space:]]*#[[:space:]]*LoadModule[[:space:]]+mpm_prefork_module' "$APACHE_CONF"; then

    sed -i -E \
        's|^[[:space:]]*#[[:space:]]*(LoadModule[[:space:]]+mpm_prefork_module.*)|\1|' \
        "$APACHE_CONF"

elif ! grep -qE '^[[:space:]]*LoadModule[[:space:]]+mpm_prefork_module' "$APACHE_CONF"; then

    echo 'LoadModule mpm_prefork_module libexec/apache2/mod_mpm_prefork.so' >> "$APACHE_CONF"

fi

# Configure the CMS DocumentRoot.
sed -i -E \
    "s|^[[:space:]]*DocumentRoot[[:space:]]+.*|DocumentRoot \"$CMS_DIR\"|" \
    "$APACHE_CONF"

# Ensure the default HTTP port is configured.
if ! grep -qE '^[[:space:]]*Listen[[:space:]]+8080([[:space:]]|$)' "$APACHE_CONF"; then
    echo "Listen $PORT" >> "$APACHE_CONF"
fi

# Ensure ServerName is configured.
if ! grep -qE '^[[:space:]]*ServerName[[:space:]]+localhost' "$APACHE_CONF"; then
    echo 'ServerName localhost' >> "$APACHE_CONF"
fi

# Ensure the conf.d directory is included.
if ! grep -qE '^[[:space:]]*Include[[:space:]]+etc/apache2/conf.d/\*\.conf' "$APACHE_CONF"; then
    echo 'Include etc/apache2/conf.d/*.conf' >> "$APACHE_CONF"
fi

# ---------------- MODULE CONFIGURATION ----------------

# Add modules only when they are not already loaded.

MODULE_CONFIG=""

ensure_module() {
    local module="$1"
    local file="$2"

    if ! grep -RqsE \
        "^[[:space:]]*LoadModule[[:space:]]+$module[[:space:]]" \
        "$PREFIX/etc/apache2" \
        --include='*.conf'; then

        [ -f "$PREFIX/libexec/apache2/$file" ] ||
            error "Required Apache module not found: $file"

        MODULE_CONFIG+="LoadModule $module libexec/apache2/$file"$'\n'
    fi
}

ensure_module rewrite_module mod_rewrite.so
ensure_module headers_module mod_headers.so

# ---------------- CREATE MANAGER CONFIG ----------------

cat > "$MANAGER_CONF" <<EOF
# ============================================================
# ScriptCMS Localhost Manager
# Apache configuration
# ============================================================

$MODULE_CONFIG
LoadModule php_module libexec/apache2/libphp.so

AddHandler php-script .php

<IfModule dir_module>
    DirectoryIndex index.php index.html
</IfModule>

<Directory "$CMS_DIR">
    Options FollowSymLinks
    AllowOverride All
    Require all granted
</Directory>

EOF

success "Apache configuration created."

# ---------------- CONFIGURATION VALIDATION ----------------

info "Validating Apache configuration..."

apachectl configtest ||
    error "Apache configuration validation failed.

Original configuration backup:
$BACKUP_DIR/httpd.conf"

success "Apache configuration is valid."

# ---------------- START APACHE ----------------

step "8/8 - STARTING LOCAL SERVER"

if pgrep -x httpd >/dev/null 2>&1; then
    info "Restarting Apache..."
    apachectl restart
else
    info "Starting Apache..."
    apachectl start
fi

sleep 2

pgrep -x httpd >/dev/null 2>&1 ||
    error "Apache failed to start."

success "Apache is running."

# ---------------- PHP VERIFICATION ----------------

PROBE_FILE=".scriptcms-check-$$.php"
PROBE_PATH="$CMS_DIR/$PROBE_FILE"
PROBE_TOKEN="SCRIPT_CMS_PHP_OK_$$"

printf '<?php echo "%s"; ?>' "$PROBE_TOKEN" > "$PROBE_PATH"

PHP_RESULT=""

PHP_RESULT="$(curl -fsS --max-time 10 "$BASE_URL/$PROBE_FILE" || true)"

rm -f "$PROBE_PATH"

if [ "$PHP_RESULT" != "$PROBE_TOKEN" ]; then
    warning "PHP verification failed."
    warning "Check Apache and PHP module configuration."
else
    success "PHP is working correctly through Apache."
fi

# ---------------- FINISH ----------------

echo
echo -e "${GREEN}"
echo "=================================================="
echo "       SCRIPTCMS INSTALLATION COMPLETED"
echo "=================================================="
echo -e "${RESET}"

echo "CMS:       $BASE_URL/"
echo "Installer: $INSTALL_URL"
echo "Manifest:  $MANIFEST"
echo
echo "To stop Apache:    apachectl stop"
echo "To restart Apache: apachectl restart"
echo

if command -v termux-open-url >/dev/null 2>&1; then
    info "Opening the ScriptCMS installation page..."
    termux-open-url "$INSTALL_URL" || warning "Could not open the browser."
else
    info "Open this address in your browser:"
    echo "$INSTALL_URL"
fi
