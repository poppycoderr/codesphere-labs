# Vim 9.1 与 Universal Ctags（Debian trixie 的包，版本固定）
FROM debian@sha256:a29215f6a35e51e22adffa17f89e9d2ef06214e64a2bad10d765c46aea49f11f
# 从 snapshot.debian.org 的固定时间点安装：trixie 主仓库只保留每个包的当前版本，安全更新之后旧版本就装不上了
RUN rm -f /etc/apt/sources.list.d/debian.sources \
 && echo 'deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/20250815T000000Z trixie main' >/etc/apt/sources.list \
 && apt-get update -qq && apt-get install -y -qq --no-install-recommends vim-nox=2:9.1.1230-2 universal-ctags=5.9.20210829.0-2 >/dev/null && rm -rf /var/lib/apt/lists/*
ENV LANG=C.UTF-8
