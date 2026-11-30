ARG UBUNTU_VERSION=26.04

FROM ubuntu:$UBUNTU_VERSION

ARG GCC_VERSION=15
ARG LLVM_VERSION=23

ARG USER_ID=1001
ARG USER_NAME=github

# Install tools needed by install scripts:
RUN apt-get update && apt-get install --no-install-recommends -y \
	ca-certificates \
	wget \
	&& rm -rf /var/lib/apt/lists/*

# Install Kitware APT repo:
# RUN wget -O - https://apt.kitware.com/kitware-archive.sh | bash -s

# Install LLVM APT repo:
RUN --mount=type=bind,source=images/ubuntu/add-llvm-apt-repository.sh,target=/tmp/run.sh \
	/tmp/run.sh $LLVM_VERSION

# Install Microsoft APT repo:
RUN --mount=type=bind,source=images/ubuntu/add-microsoft-apt-repository.sh,target=/tmp/run.sh \
	/tmp/run.sh

# Install GitHub CLI APT repo:
RUN --mount=type=bind,source=images/ubuntu/add-github-cli-apt-repository.sh,target=/tmp/run.sh \
	/tmp/run.sh

# Install miscellaneous packages:
RUN apt-get update && apt-get install --no-install-recommends -y \
	cmake \
	curl \
	gh \
	git \
	ninja-build \
	pipx \
	powershell \
	sudo \
	&& rm -rf /var/lib/apt/lists/*

# Install C++ compilers:
RUN apt-get update && apt-get install --no-install-recommends -y \
	clang-$LLVM_VERSION \
	clang-format-$LLVM_VERSION \
	clang-tidy-$LLVM_VERSION \
	g++-$GCC_VERSION \
	gcc-$GCC_VERSION \
	libclang-rt-$LLVM_VERSION-dev \
	llvm-$LLVM_VERSION \
	&& rm -rf /var/lib/apt/lists/*

# Install Python tools:
RUN PIP_NO_CACHE_DIR=1 PIPX_HOME=/opt/pipx PIPX_BIN_DIR=/usr/local/bin pipx install \
	conan

# Configure default compilers:
RUN --mount=type=bind,source=images/ubuntu/configure-compilers.ps1,target=/tmp/run.ps1 \
	/tmp/run.ps1 -GCC $GCC_VERSION -LLVM $LLVM_VERSION

# Create GitHub runner group and user:
RUN --mount=type=bind,source=images/ubuntu/configure-user.sh,target=/tmp/run.sh \
	/tmp/run.sh $USER_ID $USER_NAME

# Switch to the GitHub user:
USER $USER_ID:$USER_ID

# Configure Conan home directory:
ENV CONAN_HOME="/home/$USER_NAME/.conan2"

# Install Conan configuration and generate the vsm-host, vsm-<compiler> and default profiles:
RUN --mount=type=bind,source=library/scripts/Vasama.Actions,target=/tmp/Vasama.Actions \
	pwsh -NoProfile -Command 'Import-Module /tmp/Vasama.Actions; Install-ConanConfig -DefaultProfile | Out-Null'

# UBSan prints no stack trace by default:
ENV UBSAN_OPTIONS="print_stacktrace=1"

ENTRYPOINT ["pwsh"]

ARG IMAGE_VERSION=dev

LABEL org.opencontainers.image.source="https://github.com/vasama/actions"
LABEL org.opencontainers.image.version="$IMAGE_VERSION"
