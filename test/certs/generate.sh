#!/bin/sh

# Copyright contributors to the IBM Application Gateway Operator project

# This script creates a self-signed test certificate and key (tls.crt and
# tls.key) in this directory, unless a valid pair already exists.  The files
# are for local testing only and are not committed.

dir=`dirname $0`

if [ -f $dir/tls.key ] && \
        openssl x509 -in $dir/tls.crt -noout -checkend 86400 >/dev/null 2>&1 ; then
    exit 0
fi

openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
        -keyout $dir/tls.key -out $dir/tls.crt \
        -subj "/CN=localhost" \
        -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" || {
    echo "$0: openssl failed to create the test certificate" >&2
    exit 1
}
