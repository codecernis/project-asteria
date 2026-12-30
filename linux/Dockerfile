# Builds and tests the Linux version, on screens nobody sees.
FROM swift:6.4.4-noble
RUN apt-get update && apt-get install -y --no-install-recommends \
    libgtk-4-dev xvfb weston imagemagick x11-apps x11-utils xdotool dbus fonts-dejavu-core fonts-dejavu-extra \
 && rm -rf /var/lib/apt/lists/*
RUN apt-get update && apt-get install -y --no-install-recommends zip unzip && rm -rf /var/lib/apt/lists/*
