#! /usr/bin/env bash

set -e

DYNU_API_URL="https://api.dynu.com/v2/dns"
# Dynu domains created by this run, removed again by the cleanup trap
DYNU_DOMAINS=()

# Perform a request against the Dynu API and print the response body on stdout.
# A connection problem or a non-2xx status is reported on stderr, naming the
# request that failed and the response received, and a non-zero status is
# returned.
# usage: dynu-api-request "<description of the request>" <curl arguments...>
function dynu-api-request() {
  local description=$1
  shift
  local response status body rc=0

  if [ -z "${DYNU_API_KEY:-}" ]; then
    echo "ERROR: $description failed - DYNU_API_KEY is not set" >&2
    return 1
  fi

  # --show-error is needed as --silent hides curl's own error messages
  response=$(curl --silent --show-error \
    --write-out '\n%{http_code}' \
    -H "accept: application/json" \
    -H "API-Key: $DYNU_API_KEY" \
    -H "Content-Type: application/json" \
    "$@") || rc=$?

  if [ $rc -ne 0 ]; then
    echo "ERROR: $description failed - unable to contact the Dynu API (curl exit code $rc)" >&2
    return 1
  fi

  # --write-out appends the HTTP status code after the response body
  status=${response##*$'\n'}
  body=${response%$'\n'*}

  if [[ $status != 2* ]]; then
    echo "ERROR: $description failed - the Dynu API returned HTTP $status" >&2
    echo "       Response: ${body:-<empty response>}" >&2
    case $status in
      401|403) echo "       Check that DYNU_API_KEY is valid and not IP restricted from this address" >&2 ;;
    esac
    return 1
  fi

  printf '%s\n' "$body"
}

function add-dynu-domain() {
  local domain=$1
  local domain_id

  echo "Creating Dynu domain: $domain"

  # Reuse a domain left over from a previous run (where cleanup did not get the
  # chance to run) rather than failing to create it
  domain_id=$(get-dynu-domain-id "$domain") || return 1
  if [ -n "$domain_id" ]; then
    echo "Dynu domain $domain already exists (id $domain_id), reusing it"
    DYNU_DOMAINS+=("$domain")
    return 0
  fi

  dynu-api-request "create Dynu domain '$domain'" -X POST "$DYNU_API_URL" \
    -d '{
      "name": "'"${domain}"'",
      "ipv4Address": "1.2.3.4",
      "ttl": 60,
      "ipv4": true,
      "ipv6": false
    }' >/dev/null || return 1

  DYNU_DOMAINS+=("$domain")
  echo "Dynu domain $domain created"
}

# Print the id of a domain in the Dynu account, or nothing if the domain is not
# in the account
function get-dynu-domain-id() {
  local domain=$1
  local body

  body=$(dynu-api-request "look up Dynu domain '$domain'" -X GET "$DYNU_API_URL") || return 1
  jq -r --arg domain "$domain" '.domains[] | select(.name == $domain) | .id // empty' <<<"$body"
}

function remove-dynu-domain() {
  local domain=$1
  local domain_id

  echo "Removing dynu domain: $domain"

  domain_id=$(get-dynu-domain-id "$domain") || return 1
  if [ -z "$domain_id" ]; then
    echo "Domain $domain not found or already removed"
    return 0
  fi

  echo "Found id for dynu domain: $domain = $domain_id"
  if ! dynu-api-request "remove Dynu domain '$domain' (id $domain_id)" -X DELETE "${DYNU_API_URL}/${domain_id}" >/dev/null; then
    return 1
  fi
  echo "Domain $domain removed successfully"
}

function add-dynu-cname() {
  local subdomain=$1
  local domain=$2
  local target=$3
  local domain_id

  echo "Creating CNAME record: ${subdomain}.${domain} -> ${target}"

  domain_id=$(get-dynu-domain-id "$domain") || return 1
  if [ -z "$domain_id" ]; then
    echo "ERROR: create CNAME record ${subdomain}.${domain} failed - domain $domain was not found in the Dynu account" >&2
    return 1
  fi

  if ! dynu-api-request "create CNAME record ${subdomain}.${domain} -> ${target}" \
      -X POST "${DYNU_API_URL}/${domain_id}/record" \
      -d '{
        "nodeName": "'"${subdomain}"'",
        "recordType": "CNAME",
        "state": true,
        "host": "'"${target}"'"
      }' >/dev/null; then
    echo "       This is the acme-dns side of the $OS test - check ACMEDNS_SUBDOMAIN (${ACMEDNS_SUBDOMAIN:-<not set>}) and that the CNAME record does not already exist" >&2
    return 1
  fi

  echo "CNAME record ${subdomain}.${domain} -> ${target} created"
}

# Cleanup function to remove dynu domains on exit
function cleanup() {
  local exit_code=$?
  local domain

  if [[ ( "$OS" == *"dynu"* || "$OS" == *"acmedns"* ) ]] && [ -n "${DYNU_API_KEY:-}" ]; then
    echo "Cleaning up domains..."
    for domain in "${DYNU_DOMAINS[@]}"; do
      # keep removing the remaining domains even if one of them fails
      if ! remove-dynu-domain "$domain"; then
        echo "ERROR: could not remove Dynu domain $domain - it may still exist in the Dynu account" >&2
        exit_code=1
      fi
    done
  fi

  exit $exit_code
}

# Set up trap to run cleanup on exit
trap cleanup EXIT

if [ $# -eq 0 ]; then
  echo "Usage: $(basename "$0") <os> [<command>]"
  echo "e.g. $(basename "$0") alpine bats /getssl/test"
  echo "e.g. $(basename "$0") ubuntu 11-mixed-case.bats"
  echo "e.g. $(basename "$0") ubuntu /getssl/test/debug-test.sh -d getssl-http01.cfg"
  exit 1
fi
OS=$1

if [ $# -gt 1 ]; then
  shift
  if [ "$1" == "-d" ]; then
    DEBUG="--verbose-run --show-output-of-passing-tests "
    shift
  else
    DEBUG=""
  fi
  COMMAND=$*
  if [[ $COMMAND != bash ]] && [[ $COMMAND != /getssl/test/debug-test.sh* ]]; then
    if [[ $COMMAND != "bats /getssl/test"* ]]; then
      if [[ $COMMAND == /getssl/test* ]]; then
        COMMAND="bats ${DEBUG}$COMMAND"
      elif [[ $COMMAND == test/* ]]; then
        COMMAND="bats ${DEBUG}/getssl/$COMMAND"
      else
        COMMAND="bats ${DEBUG}/getssl/test/$COMMAND"
      fi
    fi
    if [[ $COMMAND != *.bats ]]; then
      COMMAND="${COMMAND}.bats"
    fi
  fi
else
  COMMAND="bats ${DEBUG}/getssl/test --timing"
fi
echo "Running $COMMAND"

REPO=""
if [ -n "$GITHUB_REPOSITORY" ] ; then
  REPO="$(echo "$GITHUB_REPOSITORY" | cut -d/ -f1)"
  if [[ "$REPO" == "srvrco" ]] ; then
    REPO=""
  else
    REPO="${REPO}-"
  fi
fi

ALIAS="$OS.getssl.test"
GETSSL_IDN_HOST="$OS.xn--t-r1a81lydm69gz81r.test"
STAGING=""
GETSSL_OS=$OS

if [[ "$OS" == *"duckdns"* ]]; then
  ALIAS="${REPO}${OS%-duckdns}-getssl.duckdns.org"
  STAGING="--env STAGING=true --env dynamic_dns=duckdns"
  GETSSL_OS="${OS%-duckdns}"
elif [[ "$OS" == *"dynu"* ]]; then
  ALIAS="${REPO}${OS%-dynu}-getssl.freeddns.org"
  STAGING="--env STAGING=true --env dynamic_dns=dynu"
  GETSSL_OS="${OS%-dynu}"
  echo "Creating Dynu domains for $OS ($ALIAS)..."
  add-dynu-domain "$ALIAS"
  add-dynu-domain "wild-$ALIAS"
elif [[ "$OS" == *"acmedns"* ]]; then
  ALIAS="${REPO}${OS}-getssl.freeddns.org"
  STAGING="--env STAGING=true --env dynamic_dns=acmedns"
  GETSSL_OS="${OS%-acmedns}"
  # ACMEDNS_SUBDOMAIN is needed for the CNAME target, so check the acme-dns
  # credentials before creating anything in Dynu
  : "${ACMEDNS_API_KEY:?the $OS test needs ACMEDNS_API_KEY set}"
  : "${ACMEDNS_API_USER:?the $OS test needs ACMEDNS_API_USER set}"
  : "${ACMEDNS_SUBDOMAIN:?the $OS test needs ACMEDNS_SUBDOMAIN set, it is also the target of the _acme-challenge CNAME}"
  echo "Creating Dynu domains for $OS ($ALIAS)..."
  add-dynu-domain "$ALIAS"
  add-dynu-domain "wild-$ALIAS"
  ACMEDNS_CNAME_TARGET="${ACMEDNS_SUBDOMAIN}.auth.acme-dns.io"
  add-dynu-cname "_acme-challenge" "$ALIAS" "$ACMEDNS_CNAME_TARGET"
  add-dynu-cname "_acme-challenge" "wild-$ALIAS" "$ACMEDNS_CNAME_TARGET"
elif [[ "$OS" == "bash"* ]]; then
  GETSSL_OS="alpine"
fi

if tty -s; then
  INT="-it"
else
  INT=""
fi

docker build --rm -f "test/Dockerfile-$OS" -t "getssl-$OS" .
# shellcheck disable=SC2086
docker run $INT\
  --env GETSSL_HOST=$ALIAS $STAGING \
  --env GETSSL_IDN_HOST=$GETSSL_IDN_HOST \
  --env GETSSL_OS=$GETSSL_OS \
  --env GITHUB_REPOSITORY="${GITHUB_REPOSITORY}" \
  --env DUCKDNS_TOKEN="${DUCKDNS_TOKEN}" \
  --env DYNU_API_KEY="${DYNU_API_KEY}" \
  --env ACMEDNS_API_KEY="${ACMEDNS_API_KEY}" \
  --env ACMEDNS_API_USER="${ACMEDNS_API_USER}" \
  --env ACMEDNS_SUBDOMAIN="${ACMEDNS_SUBDOMAIN}" \
  -v "$(pwd)":/getssl \
  --rm \
  --network ${PWD##*/}_acmenet \
  --network-alias $ALIAS \
  --network-alias $GETSSL_IDN_HOST \
  --network-alias "a.$OS.getssl.test" \
  --network-alias "b.$OS.getssl.test" \
  --network-alias "c.$OS.getssl.test" \
  --network-alias "d.$OS.getssl.test" \
  --network-alias "e.$OS.getssl.test" \
  --network-alias "f.$OS.getssl.test" \
  --network-alias "g.$OS.getssl.test" \
  --network-alias "h.$OS.getssl.test" \
  --network-alias "i.$OS.getssl.test" \
  --network-alias "j.$OS.getssl.test" \
  --network-alias "k.$OS.getssl.test" \
  --network-alias "wild-$OS.getssl.test" \
  --name "getssl-$OS" \
  "getssl-$OS" \
  $COMMAND

