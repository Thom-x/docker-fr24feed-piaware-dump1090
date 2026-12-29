FROM debian:bookworm-20260918 AS dump1090

ENV DUMP1090_VERSION=v11.1

# DUMP1090
RUN apt-get update && \
    apt-get install -y \
    sudo \
    git-core \
    build-essential \
    debhelper \
    librtlsdr-dev \
    pkg-config \
    libncurses5-dev \
    libbladerf-dev && \
    rm -rf /var/lib/apt/lists/*

ADD patch /patch
WORKDIR /tmp
RUN git clone -b ${DUMP1090_VERSION} --depth 1 https://github.com/flightaware/dump1090 && \
    cd dump1090 && \
    cp /patch/resources/fr24-logo.svg $PWD/public_html/images && \
    patch --ignore-whitespace -p1 -ru --force --no-backup-if-mismatch -d $PWD < /patch/flightradar24.patch && \
    make CPUFEATURES=no

FROM debian:bookworm-20260918 AS piaware

ENV DEBIAN_VERSION=bookworm
ENV PIAWARE_VERSION=v11.1

# PIAWARE
WORKDIR /tmp
RUN apt-get update && \
    apt-get install -y \
    sudo \
    git-core \
    wget \
    build-essential \
    devscripts \
    debhelper \
    tcl8.6-dev \
    autoconf \
    python3-dev \
    python3-setuptools \
    python3-wheel \
    python3-build \
    python3-pip \
    patchelf \
    python3-virtualenv \
    libz-dev \
    net-tools \
    tclx8.4 \
    tcllib \
    tcl-dev \
    chrpath \
    libssl-dev \
    itcl3 \
    python3-venv \
    init-system-helpers \
    libboost-system-dev \
    libboost-program-options-dev \
    libboost-regex-dev \
    libboost-filesystem-dev && \
    rm -rf /var/lib/apt/lists/*

# tcl-tls: FlightAware's tcltls-rebuild only backports to stretch/buster/
# bullseye. Bookworm ships tcl-tls 1.7.22-3, which satisfies piaware's
# dependency (>= 1.7.22-2+fa1).
RUN apt-get update && \
    apt-get install -y tcl-tls && \
    rm -rf /var/lib/apt/lists/*

RUN git clone -b ${PIAWARE_VERSION} --depth 1 https://github.com/flightaware/piaware_builder.git piaware_builder
WORKDIR /tmp/piaware_builder
RUN ./sensible-build.sh ${DEBIAN_VERSION} && \
    cd package-${DEBIAN_VERSION} && \
    dpkg-buildpackage -b

#ADSBEXCHANGE
# pinned commits, feel free to update to most recent commit, no major versions usually

FROM debian:bookworm-20260918 AS adsbexchange_packages

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
WORKDIR /tmp
RUN set -x && \
    apt-get update && \
    apt-get install -y --no-install-suggests --no-install-recommends \
    jq \
    git \
    uuid-runtime \
    wget \
    make \
    gcc \
    pkg-config \
    libncurses-dev \
    ncurses-bin \
    zlib1g-dev \
    zlib1g \
    libzstd-dev \
    python3-venv \
    python3-dev  \
    libncurses6

FROM adsbexchange_packages AS adsbexchange
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
WORKDIR /tmp
RUN set -x && \
    mkdir -p /usr/local/share/adsbexchange/ && \
    SRCTMP=/srctmp && \
    # readsb as a feed client
    URL=https://github.com/adsbxchange/readsb && \
    COMMIT_READSB=d2865482e56d011a64ee3494caed0c3485f50f8a && \
    mkdir -p $SRCTMP && wget -O ${SRCTMP}.tar.gz ${URL}/archive/${COMMIT_READSB}.tar.gz && tar xf ${SRCTMP}.tar.gz -C ${SRCTMP} --strip-components=1 && \
    pushd ${SRCTMP} && \
    echo "$COMMIT_READSB" > READSB_VERSION && \
    cat READSB_VERSION && \
    make -j "$(nproc)" AIRCRAFT_HASH_BITS=12 && \
    cp -v -T readsb /usr/local/share/adsbexchange/readsb && \
    popd && \
    ldconfig && \
    rm -rf ${SRCTMP} ${SRCTMP}.tar.gz && \
    # mlat-client
    URL=https://github.com/wiedehopf/mlat-client &&\
    COMMIT_MLAT_CLIENT=28ae4f7409c9dfddd2bb8984baadce5d31fdc8e3 && \
    mkdir -p $SRCTMP && wget -O ${SRCTMP}.tar.gz ${URL}/archive/${COMMIT_MLAT_CLIENT}.tar.gz && tar xf ${SRCTMP}.tar.gz -C ${SRCTMP} --strip-components=1 && \
    pushd ${SRCTMP} && \
    VENV="/usr/local/share/adsbexchange/venv" && \
    python3 -m venv "${VENV}" && \
    source "${VENV}/bin/activate" && \
    ./setup.py build && \
    ./setup.py install && \
    deactivate && \
    popd && \
    ldconfig && \
    rm -rf ${SRCTMP} ${SRCTMP}.tar.gz && \
    # adsbexchange-stats
    URL=https://github.com/adsbxchange/adsbexchange-stats && \
    COMMIT_ADSBEXCHANGE_STATS=cbe5febf7e70e518d5a3550d3a2c8375b8a43c24 && \
    mkdir -p $SRCTMP && wget -O ${SRCTMP}.tar.gz ${URL}/archive/${COMMIT_ADSBEXCHANGE_STATS}.tar.gz && tar xf ${SRCTMP}.tar.gz -C ${SRCTMP} --strip-components=1 && \
    cp -v -T ${SRCTMP}/json-status /usr/local/share/adsbexchange/json-status && \
    rm -rf ${SRCTMP} ${SRCTMP}.tar.gz && \
    # readsb: simple tests
    /usr/local/share/adsbexchange/readsb --version && \
    # mlat-client: simple test
    /usr/local/share/adsbexchange/venv/bin/python3 -c 'import mlat.client'

FROM debian:bookworm-20260918 AS radarbox

# git -c 'versionsort.suffix=-' ls-remote --tags --sort='v:refname' 'https://github.com/mutability/mlat-client.git' | cut -d '/' -f 3 | grep '^v.*' | tail -1
ENV RADARBOX_MLAT_VERSION=v0.2.13

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
WORKDIR /tmp
RUN set -x && \
    dpkg --add-architecture armhf && \
    apt-get update && \
    apt-get install -y --no-install-suggests --no-install-recommends \
        ca-certificates \
        binutils \
        wget \
        gnupg \
        build-essential \
        git \
        python3-minimal \
        python3-distutils \
        python3-venv \
        libpython3-dev \
        libc6:armhf \
        libcurl4:armhf \
        libglib2.0-0:armhf \
        libjansson4:armhf \
        libprotobuf-c1:armhf \
        librtlsdr0:armhf \
        libbladerf2:armhf \
        netbase \
        xz-utils  && \
    rm -rf /var/lib/apt/lists/* && \
    dpkg --add-architecture armhf && \
    apt-key adv --keyserver hkp://keyserver.ubuntu.com:80 --recv-keys 1D043681 && \
    bash -c "echo 'deb https://apt.rb24.com/ bookworm main' > /etc/apt/sources.list.d/rb24.list" && \
    apt-get update && \
    # rbfeeder is native on arm64 (no QEMU); armhf everywhere else
    # (amd64 runs it through QEMU, armhf natively)
    if [ "$(dpkg --print-architecture)" = "arm64" ]; then \
        RB_ARCH=arm64; RB_ELF_MACHINE=AArch64; \
    else \
        RB_ARCH=armhf; RB_ELF_MACHINE=ARM; \
    fi && \
    # download rbfeeder deb
    cd /tmp && \
    apt-get download rbfeeder:${RB_ARCH} && \
    # extract rbfeeder deb
    ar xv ./rbfeeder_*_${RB_ARCH}.deb && \
    # bookworm has a merged /usr (/lib, /bin are symlinks): keep them, or
    # extracting the package replaces /lib and breaks every binary
    tar --keep-directory-symlink -xvf ./data.tar.xz -C / && \
    # the extracted binaries must match the expected architecture
    readelf -h /usr/bin/rbfeeder | grep -Eq "Machine:[[:space:]]+${RB_ELF_MACHINE}$" && \
    readelf -h /usr/bin/dump1090-rb | grep -Eq "Machine:[[:space:]]+${RB_ELF_MACHINE}$" && \
    # mlat-client
    SRCTMP=/srctmp && \
    URL=https://github.com/mutability/mlat-client && \
    mkdir -p $SRCTMP && wget -O ${SRCTMP}.tar.gz ${URL}/archive/refs/tags/${RADARBOX_MLAT_VERSION}.tar.gz && tar xf ${SRCTMP}.tar.gz -C ${SRCTMP} --strip-components=1 && \
    pushd ${SRCTMP} && \
    VENV="/usr/local/share/radarbox-mlat-client/venv" && \
    python3 -m venv "${VENV}" && \
    source "${VENV}/bin/activate" && \
    ./setup.py build && \
    ./setup.py install && \
    deactivate && \
    popd && \
    rm -rf ${SRCTMP} ${SRCTMP}.tar.gz && \
    # mlat-client: simple test
    /usr/local/share/radarbox-mlat-client/venv/bin/python3 -c 'import mlat.client' && \
    cp /usr/bin/rbfeeder /usr/bin/rbfeeder_${RB_ARCH}

FROM debian:bookworm-20260918 AS rbfeeder_fixcputemp
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ADD rbfeeder_fixcputemp ./
RUN set -x && \
    apt-get update && \
    apt-get install -y --no-install-suggests --no-install-recommends \
        build-essential
ARG TARGETARCH
# The preload library must match rbfeeder's architecture: native build on arm64
# (rbfeeder arm64) and arm (rbfeeder armhf), armhf cross build on amd64.
RUN if [ "$TARGETARCH" = "amd64" ]; then \
        apt-get install -y crossbuild-essential-armhf && \
        make CC=arm-linux-gnueabihf-gcc && \
        ELF_MACHINE=ARM \
    ; else \
        make && \
        if [ "$TARGETARCH" = "arm64" ]; then ELF_MACHINE=AArch64; else ELF_MACHINE=ARM; fi \
    ; fi && \
    readelf -h librbfeeder_fixcputemp.so | grep -Eq "Machine:[[:space:]]+${ELF_MACHINE}$"

# CONFD
FROM debian:bookworm-20260918-slim AS confd

ADD confd/confd.tar.gz /opt/confd/
RUN ARCH=$(dpkg --print-architecture) && \
    cp "/opt/confd/bin/confd-$ARCH" /opt/confd/bin/confd && \
    chmod +x /opt/confd/bin/confd && \
    rm /opt/confd/bin/confd-*

# ONE STAGE COPY ALL
FROM debian:bookworm-20260918-slim AS copyall

COPY --from=dump1090 /tmp/dump1090/dump1090 /copy_root/usr/lib/fr24/
COPY --from=dump1090 /tmp/dump1090/public_html /copy_root/usr/lib/fr24/public_html
COPY --from=piaware /tmp/piaware_builder /copy_root/piaware_builder
COPY --from=adsbexchange  /usr/local/share/adsbexchange /copy_root/usr/local/share/adsbexchange
RUN mv /copy_root/piaware_builder/piaware_*_*.deb /copy_root/piaware.deb && \
    rm -rf /copy_root/piaware_builder
COPY --from=confd /opt/confd/bin/confd /copy_root/opt/confd/bin/
COPY --from=radarbox /usr/bin/rbfeeder_* /copy_root/usr/bin/
COPY --from=radarbox /usr/bin/dump1090-rb /copy_root/usr/bin/dump1090-rbs
COPY --from=radarbox /usr/local/share/radarbox-mlat-client /copy_root/usr/local/share/radarbox-mlat-client
COPY --from=rbfeeder_fixcputemp ./librbfeeder_fixcputemp.so /copy_root/usr/lib/rbfeeder/librbfeeder_fixcputemp.so
ADD build /copy_root/build

FROM debian:bookworm-20260918-slim AS serve

ENV DEBIAN_VERSION=bookworm
ENV RTL_SDR_VERSION=v2.0.3

ENV FR24FEED_AMD64_VERSION=1.0.57-1
ENV FR24FEED_ARMHF_VERSION=1.0.57-1
ENV FR24FEED_ARM64_VERSION=1.0.57-1

ENV PLANEFINDER_AMD64_VERSION=5.0.162
ENV PLANEFINDER_ARM64_VERSION=5.1.440
ENV PLANEFINDER_ARMHF_VERSION=5.0.161

ENV S6_OVERLAY_VERSION=3.2.0.2

# Services startup
ENV SERVICE_ENABLE_DUMP1090=true
ENV SERVICE_ENABLE_PIAWARE=true
ENV SERVICE_ENABLE_FR24FEED=true
ENV SERVICE_ENABLE_HTTP=true
ENV SERVICE_ENABLE_IMPORT_OVER_NETCAT=false
ENV SERVICE_ENABLE_ADSBEXCHANGE=false
ENV SERVICE_ENABLE_PLANEFINDER=false
ENV SERVICE_ENABLE_OPENSKY=false
ENV SERVICE_ENABLE_ADSBFI=false
ENV SERVICE_ENABLE_AIRPLANESLIVE=false
ENV SERVICE_ENABLE_RADARBOX=false
ENV SERVICE_ENABLE_ADSBHUB=false
ENV SERVICE_ENABLE_PLANETRACK=false
ENV SERVICE_ENABLE_THEAIRTRAFFIC=false
ENV SERVICE_ENABLE_ULSTERRADAR=false
ENV SERVICE_ENABLE_KOLUJE=false
ENV SERVICE_ENABLE_BIAST=false

# System properties
ENV SYSTEM_HTTP_ULIMIT_N=-1
ENV SYSTEM_FR24FEED_ULIMIT_N=-1

LABEL maintainer="maugin.thomas@gmail.com"

# COPY ALL
COPY --from=copyall /copy_root/ /

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

RUN arch=$(dpkg --print-architecture) && \
    apt-get update && \
    # rtl-sdr
    apt-get install -y \
    wget \
    xz-utils \
    devscripts \
    libusb-1.0-0-dev \
    pkg-config \
    ca-certificates \
    git-core \
    cmake \
    build-essential \
    # piaware
    libboost-system-dev \
    libboost-program-options-dev \
    libboost-regex-dev \
    libboost-filesystem-dev \
    libtcl \
    net-tools \
    tclx \
    tcl \
    tcllib \
    itcl3 \
    librtlsdr-dev \
    pkg-config \
    libncurses5-dev \
    libbladerf-dev \
    # adsbexchange
    jq \
    ncurses-bin \
    zlib1g \
    libncurses6 \
    python3-venv \
    curl \
    gzip \
    # nginx
    nginx \
    # radarbox
    build-essential \
    python3-minimal \
    python3-distutils \
    netbase \
    && \
    if [ "${arch}" = "amd64" ]; then \
        # amd64 runs the armhf rbfeeder through QEMU
        dpkg --add-architecture armhf && \
        apt-get update && \
        apt-get install -y \
            libc6:armhf \
            libcurl4:armhf \
            libglib2.0-0:armhf \
            libjansson4:armhf \
            libprotobuf-c1:armhf \
            librtlsdr0:armhf \
            libbladerf2:armhf \
            qemu-user-static && \
        ldconfig; \
    else \
        # armhf and arm64 run native rbfeeder with native libs, no QEMU
        apt-get update && \
        apt-get install -y \
            libc6 \
            libcurl4 \
            libglib2.0-0 \
            libjansson4 \
            libprotobuf-c1 \
            librtlsdr0 \
            libbladerf2; \
    fi && \
    { find /usr/bin -regex '/usr/bin/qemu-.*-static' | grep -v qemu-arm-static | xargs rm -vf {} || true; } && \
    # Simple checks qemu: needed on amd64 only, must be absent elsewhere
    if [ "${arch}" = "amd64" ]; then \
        qemu-arm-static --version; \
    else \
        ! command -v qemu-arm-static; \
    fi && \
    # RTL-SDR
    cd /tmp && \
    mkdir -p /etc/modprobe.d && \
    echo 'blacklist r820t' >> /etc/modprobe.d/raspi-blacklist.conf && \
    echo 'blacklist rtl2832' >> /etc/modprobe.d/raspi-blacklist.conf && \
    echo 'blacklist rtl2830' >> /etc/modprobe.d/raspi-blacklist.conf && \
    echo 'blacklist dvb_usb_rtl28xxu' >> /etc/modprobe.d/raspi-blacklist.conf && \
    git clone -b ${RTL_SDR_VERSION} --depth 1 https://github.com/osmocom/rtl-sdr.git && \
    mkdir rtl-sdr/build && \
    cd rtl-sdr/build && \
    cmake ../ -DINSTALL_UDEV_RULES=ON -DDETACH_KERNEL_DRIVER=ON && \
    make && \
    make install && \
    # make the freshly built librtlsdr win over the distro one on every arch
    # (multiarch dirs sort before /usr/local/lib on arm, needed for RTL-SDR Blog V4)
    echo /usr/local/lib > /etc/ld.so.conf.d/00-rtlsdr-local.conf && \
    apt-get purge -y librtlsdr0 librtlsdr-dev && \
    ldconfig && \
    rm -rf /tmp/rtl-sdr && \
    # Install dependencies
    apt-get install -y \
    procps \
    libssl-dev \
    tcl-dev \
    chrpath \
    netcat-openbsd \
    tcl-tls \
    # piaware's bookworm package depends on rsyslog (bullseye's didn't);
    # installed for the dependency only, s6 doesn't start it
    rsyslog && \
    # DUMP1090
    mkdir -p /usr/lib/fr24/public_html/data && \
    rm /usr/lib/fr24/public_html/config.js && \
    rm /usr/lib/fr24/public_html/layers.js && \
    /usr/lib/fr24/dump1090 --version && \
    { ldd /usr/lib/fr24/dump1090 | grep -q '/usr/local/lib/librtlsdr.so.0' || { ldd /usr/lib/fr24/dump1090; exit 1; }; } && \
    # PIAWARE
    cd / && \
    dpkg -i piaware.deb && \
    rm /etc/piaware.conf && \
    rm /piaware.deb && \
    /usr/bin/piaware -v && \
    # OPENSKY
    mkdir -p /src/opensky-feeder && \
    cd /src/opensky-feeder && \
    DOWNLOAD_ARCH=$(case ${arch:-amd64} in \
        "amd64")echo "amd64" ;; \
        "armhf")echo "armhf" ;; \
        "arm64")echo "arm64" ;; esac) && \
    echo "DOWNLOAD_ARCH=$DOWNLOAD_ARCH" && \
    wget https://opensky-network.org/files/firmware/opensky-feeder_latest_${DOWNLOAD_ARCH}.deb && \
    ar vx ./*.deb && \
    tar --keep-directory-symlink -xvf data.tar.xz -C / && \
    rm ./*.deb && \
    mkdir -p /var/lib/openskyd/conf.d && \
    # Radarbox : create symlink for rbfeeder wrapper
    mv /build/rbfeeder_wrapper.sh /usr/bin/rbfeeder_wrapper.sh && \
    ln -s /usr/bin/rbfeeder_wrapper.sh /usr/bin/rbfeeder && \
    # nginx
    find /usr/lib/fr24/public_html -type d -print0 | xargs -0 chmod 0755 && \
    find /usr/lib/fr24/public_html -type f -print0 | xargs -0 chmod 0644 && \
    rm -rf /var/www/html && \
    sed -i 's/listen 80 default_server;/listen 8080 default_server;/g' /etc/nginx/sites-available/default && \
    sed -i 's/listen \[::\]:80 default_server;/listen \[::\]:8080 default_server;/g' /etc/nginx/sites-available/default && \
    sed -i 's#access_log .*;#access_log /dev/stdout;#' /etc/nginx/nginx.conf && \
    sed -i 's#error_log .*;#error_log /dev/stderr;#' /etc/nginx/nginx.conf && \
    ln -s /usr/lib/fr24/public_html /var/www/html && \
    /usr/sbin/nginx -v && \
    # FR24FEED
    /build/fr24feed.sh && \
    /fr24feed/fr24feed/fr24feed --version && \
    # ADSBEXCHANGE
    /usr/local/share/adsbexchange/venv/bin/mlat-client --help && \
    /usr/local/share/adsbexchange/readsb --version && \
    # PLANEFINDER
    /build/planefinder.sh && \
    /planefinder/pfclient --version && \
    # RADARBOX
    /usr/local/share/radarbox-mlat-client/venv/bin/mlat-client --help && \
    /usr/bin/rbfeeder --version && \
    if [ "${arch}" != "amd64" ]; then \
        rbfeeder_bin=/usr/bin/rbfeeder_armhf; \
        if [ "${arch}" = "arm64" ]; then rbfeeder_bin=/usr/bin/rbfeeder_arm64; fi; \
        rbdeps=$(ldd "$rbfeeder_bin") && \
        ! grep -q 'not found' <<< "$rbdeps" && \
        grep -q '/usr/local/lib/librtlsdr.so.0' <<< "$rbdeps" || { echo "$rbdeps"; exit 1; }; \
    fi && \
    # CONFD
    /opt/confd/bin/confd --version && \
    # S6 OVERLAY
    /build/s6-overlay.sh && \
    # CLEAN
    rm -rf /build && \
    apt-get purge -y \
    xz-utils \
    build-essential \
    devscripts \
    pkg-config \
    git-core \
    cmake && \
    apt autoremove -y && \
    rm -rf /var/lib/apt/lists/*

COPY /root /

EXPOSE 8754 8080 30001 30002 30003 30004 30005 30104

ENTRYPOINT ["/init"]
