# 제3자 소프트웨어 고지: portran-telemetry

실행 파일 `portran-telemetry` 에는 아래 제3자 코드가 함께 빌드돼 들어 있으며, 그 코드는 아래 라이선스를 따름.

## asn1c

| 항목 | 내용 |
|---|---|
| 쓰이는 곳 | F1AP, NGAP, NR RRC 디코더. asn1c 가 함께 내놓는 런타임 코드(skeleton)가 실행 파일에 들어감 |
| 출처 | https://github.com/mouse07410/asn1c, 커밋 `940dd5fa9f3917913fd487b13dfddfacd0ded06e` |
| 수정 | telemetry 저장소의 `asn1/patches/` 에 있는 패치를 적용함. 패치마다 고친 까닭은 그 저장소의 `asn1/README.md` 에 있음 |
| 라이선스 | BSD-2-Clause |

```
Copyright (c) 2003-2017  Lev Walkin <vlm@lionet.info> and contributors.
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
SUCH DAMAGE.
```
