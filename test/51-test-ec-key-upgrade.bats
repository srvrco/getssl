#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'


key_curve() {
    openssl ec -in "$1" -noout -text 2>/dev/null \
        | awk '/ASN1 OID:/ { print $3; exit }'
}

certificate_curve() {
    openssl x509 -in "$1" -noout -text 2>/dev/null \
        | awk '/ASN1 OID:/ { print $3; exit }'
}

key_algorithm() {
    if openssl rsa -in "$1" -noout 2>/dev/null; then
        echo "rsa"
    else
        key_curve "$1"
    fi
}

certificate_algorithm() {
    local alg
    alg=$(openssl x509 -in "$1" -noout -text 2>/dev/null \
        | awk '/Public Key Algorithm:/ { print $4; exit }')
    case "$alg" in
        rsaEncryption) echo "rsa" ;;
        id-ecPublicKey) certificate_curve "$1" ;;
        *) echo "$alg" ;;
    esac
}

# This is run for every test
teardown() {
    [ -n "$BATS_TEST_COMPLETED" ] || touch $BATS_RUN_TMPDIR/failed.skip
}

setup() {
    [ ! -f $BATS_RUN_TMPDIR/failed.skip ] || skip "skipping tests after first failure"
    export CURL_CA_BUNDLE=/root/pebble-ca-bundle.crt
}

teardown_file() {
    cleanup_environment
}

@test "Create certificate with a prime256v1 (P-256) key" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    CONFIG_FILE="getssl-http01-no-ari.cfg"
    setup_environment
    init_getssl
    cat <<- 'EOF' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
PRIVATE_KEY_ALG="prime256v1"
UPGRADE_PRIME256V1="false"
EOF
    create_certificate
    assert_success
    check_output_for_errors

    assert_equal "$(key_curve "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key")" "prime256v1"
    assert_equal "$(certificate_curve "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt")" "prime256v1"
}

@test "Renew certificate and upgrade key and certificate to secp384r1 (P-384)" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    cat <<- 'EOF' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
PRIVATE_KEY_ALG="prime256v1"
EOF

    run ${CODE_DIR}/getssl -U -d $GETSSL_HOST
    assert_success
    refute_line --partial "certificate is valid for more than"
    assert_line --partial "WARNING: PRIVATE_KEY_ALG 'prime256v1' is being upgraded to secp384r1"
    assert_line --partial "recreating it as secp384r1"
    assert_line --partial "renewing with secp384r1"
    check_output_for_errors

    assert_equal "$(key_curve "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key")" "secp384r1"
    assert_equal "$(certificate_curve "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt")" "secp384r1"
}

@test "Create certificate with an RSA key" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    CONFIG_FILE="getssl-http01-no-ari.cfg"
    setup_environment
    init_getssl
    cat <<- 'EOF' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
PRIVATE_KEY_ALG="rsa"
DOMAIN_KEY_LENGTH=2048
EOF
    create_certificate
    assert_success
    check_output_for_errors

    assert_equal "$(key_algorithm "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key")" "rsa"
    assert_equal "$(certificate_algorithm "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt")" "rsa"
    cp "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key" \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key.orig"
}

@test "Renew certificate and confirm the key and certificate remain RSA" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi

    run ${CODE_DIR}/getssl -U -d -f $GETSSL_HOST
    assert_success
    check_output_for_errors

    assert_equal "$(key_algorithm "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key")" "rsa"
    assert_equal "$(certificate_algorithm "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.crt")" "rsa"
    assert_files_equal \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key.orig" \
        "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/${GETSSL_CMD_HOST}.key"
}
