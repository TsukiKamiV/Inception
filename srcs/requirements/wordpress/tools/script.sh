#!/bin/bash
set -e

WP_PATH=/var/www/html
DB_PASSWORD=$(cat /run/secrets/db_password)
WP_ADMIN_PASSWORD=$(cat /run/secrets/credentials)
WP_USER_PASSWORD=$(cat /run/secrets/user_password)

mkdir -p ${WP_PATH}
cd ${WP_PATH}

# 🔧 FIX: 始终确保WP-CLI可用
if ! command -v wp &> /dev/null; then
    echo "Installing WP-CLI..."
    curl -O https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
    chmod +x wp-cli.phar
    mv wp-cli.phar /usr/local/bin/wp
fi

# WordPress文件下载
if [ ! -f "${WP_PATH}/wp-load.php" ]; then
    echo "WordPress not found. Initializing..."
    wp core download --allow-root
    echo "WordPress downloaded."
else
    echo "WordPress already exists. Skipping download."
fi

# wp-config.php创建
if [ ! -f "${WP_PATH}/wp-config.php" ]; then
    echo "Creating wp-config.php..."
    wp config create \
        --allow-root \
        --path=${WP_PATH} \
        --dbname=${WORDPRESS_DB_NAME} \
        --dbuser=${WORDPRESS_DB_USER} \
        --dbpass=${DB_PASSWORD} \
        --dbhost=${WORDPRESS_DB_HOST} \
        --skip-check
    echo "wp-config.php created."
else
    echo "wp-config.php already exists. Skipping creation."
fi

# 等待MariaDB
echo "Waiting for MariaDB to be ready..."
until mariadb \
    -h"${WORDPRESS_DB_HOST}" \
    -u"${WORDPRESS_DB_USER}" \
    -p"${DB_PASSWORD}" \
    -e "SELECT 1" >/dev/null 2>&1
do
    echo "MariaDB is not ready yet..."
    sleep 5
done
echo "MariaDB is ready."

# WordPress核心安装
if ! wp core is-installed --allow-root --path=${WP_PATH}; then
    echo "Installing WordPress core..."
    wp core install \
        --allow-root \
        --path=${WP_PATH} \
        --url=${WORDPRESS_URL} \
        --title="${WORDPRESS_TITLE}" \
        --admin_user=${WORDPRESS_ADMIN_USER} \
        --admin_password=${WP_ADMIN_PASSWORD} \
        --admin_email=${WORDPRESS_ADMIN_EMAIL}
    echo "WordPress core installed."
else
    echo "WordPress core already installed."
fi

# 创建用户
if ! wp user get ${WORDPRESS_USER} --allow-root --path=${WP_PATH} >/dev/null 2>&1; then
    echo "Creating WordPress user..."
    wp user create \
        ${WORDPRESS_USER} \
        ${WORDPRESS_USER_EMAIL} \
        --user_pass=${WP_USER_PASSWORD} \
        --role=${WORDPRESS_USER_ROLE} \
        --allow-root \
        --path=${WP_PATH}
    echo "WordPress user created."
else
    echo "WordPress user already exists."
fi

echo "Starting php-fpm..."
exec /usr/sbin/php-fpm8.2 -F