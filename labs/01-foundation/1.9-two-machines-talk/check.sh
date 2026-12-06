#!/usr/bin/env bash
# Lab 1.9 check on lab1. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016,SC2088
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

export PCAP=/tmp/capture.pcap
LAB2_IP=$(getent hosts lab2 | awk '{print $1; exit}')
export LAB2_IP

check "/tmp/capture.pcap is a capture file" 'tcpdump -nn -r "$PCAP" -c 1'
check "the capture contains the request GET /hello.txt" \
  'tcpdump -nn -r "$PCAP" -A 2>/dev/null | grep -q "GET /hello.txt"'
check "that request came from lab2" \
  'test -n "$LAB2_IP" && tcpdump -nn -A -r "$PCAP" "src host $LAB2_IP and tcp dst port 8000" 2>/dev/null | grep -q "GET /hello.txt"'
check "~/answers/lab2-ip.txt holds lab2's IP address" \
  'test -n "$LAB2_IP" && test "$(head -n 1 /home/learner/answers/lab2-ip.txt | tr -d "[:space:]")" = "$LAB2_IP"'
info "lab2 is $LAB2_IP"
finish
