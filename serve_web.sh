#!/bin/bash
# 启动《细胞阵地》网页版局域网服务：http://<本机局域网IP>:8090/
cd "$(dirname "$0")" || exit 1
exec python3 -m http.server 8090 --bind 0.0.0.0 --directory build
