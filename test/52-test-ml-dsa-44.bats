#! /usr/bin/env bats

load '/bats-support/load.bash'
load '/bats-assert/load.bash'
load '/getssl/test/test_helper.bash'

setup() {
    export CURL_CA_BUNDLE=/root/pebble-ca-bundle.crt
}

teardown_file() {
    cleanup_environment
}

@test "Create a certificate with an ML-DSA-44 key" {
    if [ -n "$STAGING" ]; then
        skip "Using staging server, skipping internal test"
    fi
    if ! openssl genpkey -algorithm ML-DSA-44 -out /dev/null 2>/dev/null; then
        skip "OpenSSL does not support ML-DSA-44"
    fi

    # shellcheck disable=SC2034
    CONFIG_FILE="getssl-http01-no-ari.cfg"
    setup_environment
    init_getssl
    cat <<- 'EOF_CONFIG' > "${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}/getssl_test_specific.cfg"
PRIVATE_KEY_ALG="ML-DSA-44"
EOF_CONFIG

    create_certificate
    assert_success
    check_output_for_errors

    # Verify the key is created with the correct algorithim
    local domain_dir="${INSTALL_DIR}/.getssl/${GETSSL_CMD_HOST}"
    run openssl pkey -in "${domain_dir}/${GETSSL_CMD_HOST}.key" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"

    # Verify the certificate is created with the correct algorithim
    run openssl x509 -in "${domain_dir}/${GETSSL_CMD_HOST}.crt" -noout -text
    assert_success
    assert_output --partial "ML-DSA-44"
}

