#!/bin/bash
CTBVER=%1
docker buildx build . --build-arg CTBVER=$CTBVER --platform linux/amd64,linux/arm64 -t ctbrec-alpine:$CTBVER --load

