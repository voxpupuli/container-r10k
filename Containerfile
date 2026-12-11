
# renovate: datasource=rubygems depName=r10k
ARG RUBYGEM_R10K=5.0.3
# renovate: datasource=rubygems depName=openvox
ARG RUBYGEM_OPENVOX=9.5.0

FROM docker.io/library/alpine:3.25 AS builder
ARG RUBYGEM_R10K
ARG RUBYGEM_OPENVOX

WORKDIR /build
RUN apk add --no-cache \
    gcc \
    libffi-dev \
    make \
    musl-dev \
    ruby-dev

RUN gem install --no-doc r10k:"${RUBYGEM_R10K}" \
    && gem install --no-doc openvox:"${RUBYGEM_OPENVOX}" \
    && gem install --no-doc toml rexml syslog

###############################################################################

FROM docker.io/library/alpine:3.25
ARG RUBYGEM_R10K
ARG RUBYGEM_OPENVOX

ARG PUPPET_CONTROL_REPO="https://github.com/voxpupuli/controlrepo.git"
ENV PUPPET_CONTROL_REPO=$PUPPET_CONTROL_REPO
ENV HOME=/home/puppet

LABEL org.label-schema.maintainer="Voxpupuli Team <voxpupuli@groups.io>" \
      org.label-schema.vendor="Voxpupuli" \
      org.label-schema.url="https://github.com/voxpupuli/container-r10k" \
      org.label-schema.name="Vox Pupuli r10k" \
      org.label-schema.license="AGPL-3.0-or-later" \
      org.label-schema.vcs-url="https://github.com/voxpupuli/container-r10k" \
      org.label-schema.schema-version="1.0" \
      org.label-schema.dockerfile="/Containerfile" \
      org.label-schema.version="$RUBYGEM_R10K"

RUN apk update && apk upgrade \
    && apk add --no-cache \
       curl \
       git \
       libssh2 \
       musl \
       openssh-client \
       ruby \
       ruby-rugged \
    && rm /var/cache/apk/*

COPY container-entrypoint.d /container-entrypoint.d
COPY container-entrypoint.sh Containerfile /
COPY --from=builder /usr/lib/ruby/gems /usr/lib/ruby/gems

RUN mkdir -p /etc/puppetlabs/r10k /opt/puppetlabs/bin /opt/puppetlabs/puppet/cache/r10k /etc/puppetlabs/code/environments /home/puppet/.ssh \
    && ln -s "$(ruby -rrubygems -e 'puts Gem.bin_path("r10k", "r10k", ARGV.fetch(0))' "${RUBYGEM_R10K}")" /usr/local/bin/r10k \
    && ln -s "$(ruby -rrubygems -e 'puts Gem.bin_path("openvox", "puppet", ARGV.fetch(0))' "${RUBYGEM_OPENVOX}")" /opt/puppetlabs/bin/puppet \
    && chmod +x /container-entrypoint.sh /container-entrypoint.d/*.sh

#  get git to not complain about the volume being owned by a different user
RUN git config --system --add safe.directory '/etc/puppetlabs/code/*' \
    && git config --system --add safe.directory '/opt/puppetlabs/puppet/cache/r10k/*'

# group 0 writable (setgid on dirs)
# /etc/passwd too, so the entrypoint can append an entry for the
# running UID (openssh requires one)
# https://developers.redhat.com/blog/2020/10/26/adapting-docker-and-kubernetes-containers-to-run-on-red-hat-openshift-container-platform#volume_mounts:~:text=Applications%20requiring%20the%20user%27s%20name
RUN chgrp -R 0 /etc/puppetlabs /opt/puppetlabs/puppet/cache /home/puppet \
    && chmod -R g=u /etc/puppetlabs /opt/puppetlabs/puppet/cache /home/puppet \
    && find /etc/puppetlabs /opt/puppetlabs/puppet/cache /home/puppet -type d -exec chmod g+s {} + \
    && chmod g=u /etc/passwd

# Keep each release version next to its checksum for Renovate.
ARG SUPERCRONIC_AMD64_VERSION=v0.2.45
ARG SUPERCRONIC_AMD64_SHA256=bb6da5af8d5547c9a5cbb4cf58d9f5541f0433df2188bfe4f1a54b04ad253db6
ARG SUPERCRONIC_ARM64_VERSION=v0.2.45
ARG SUPERCRONIC_ARM64_SHA256=c0f21174f7bb3c80a9b33567ba0cfbeb3e51e765fe9808267ba72a1ac88c3dba
ARG SUPERCRONIC_BASE_URL=https://github.com/aptible/supercronic/releases/download
ARG TARGETARCH

RUN set -eux; \
    ARCH="${TARGETARCH:-$(uname -m)}"; \
    case "${ARCH}" in \
      amd64|x86_64) \
        SUPERCRONIC_BIN="supercronic-linux-amd64"; \
        SUPERCRONIC_VERSION="${SUPERCRONIC_AMD64_VERSION}"; \
        SUPERCRONIC_SHA256="${SUPERCRONIC_AMD64_SHA256}"; \
        ;; \
      arm64|aarch64) \
        SUPERCRONIC_BIN="supercronic-linux-arm64"; \
        SUPERCRONIC_VERSION="${SUPERCRONIC_ARM64_VERSION}"; \
        SUPERCRONIC_SHA256="${SUPERCRONIC_ARM64_SHA256}"; \
        ;; \
      *) \
        echo "Unsupported architecture: ${ARCH}"; \
        exit 1; \
        ;; \
    esac; \
    curl -fsSL --retry 3 \
        -o /usr/local/bin/supercronic \
        "${SUPERCRONIC_BASE_URL}/${SUPERCRONIC_VERSION}/${SUPERCRONIC_BIN}"; \
    printf '%s  %s\n' "${SUPERCRONIC_SHA256}" /usr/local/bin/supercronic \
        | sha256sum -c -; \
    chmod 0755 /usr/local/bin/supercronic

# Keep HOME and runtime-generated passwd entry by podman aligned.
WORKDIR /home/puppet

# GID 0 is what matters here, UID can be set freely
USER 64604:0

ENTRYPOINT ["/container-entrypoint.sh"]
CMD ["help"]
