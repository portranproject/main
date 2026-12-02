# 제3자 소프트웨어 고지: portran-detection

실행 파일 `portran-detector` 에는 아래 제3자 코드가 함께 빌드돼 들어 있으며, 그 코드는 아래 라이선스를 따름.

## JSON for Modern C++ 3.11.3

| 항목 | 내용 |
|---|---|
| 쓰이는 곳 | JSON 처리. 헤더 하나로 된 라이브러리이며 detection 저장소의 `third_party/nlohmann/json.hpp` 에 있음 |
| 출처 | https://github.com/nlohmann/json, 태그 `v3.11.3` |
| 수정 | 없음 |
| 라이선스 | MIT |

```
MIT License

Copyright (c) 2013-2022 Niels Lohmann

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

이 라이브러리에는 아래 코드가 들어 있음 (nlohmann/json 의 README 와 `json.hpp` 안의 표기에서 옮김).

| 코드 | 라이선스 | 저작권 |
|---|---|---|
| UTF-8 디코더 | MIT (위와 같은 조건) | Copyright (c) 2008-2009 Björn Hoehrmann <bjoern@hoehrmann.de> |
| Grisu2 알고리즘을 조금 고친 것 | MIT (위와 같은 조건) | Copyright (c) 2009 Florian Loitsch |
| Hedley | CC0-1.0 | 2016-2021 Evan Nemerson <evan@nemerson.com> |
| Google Abseil 의 일부 (`absl/utility/utility.h`) | Apache License 2.0 (https://www.apache.org/licenses/LICENSE-2.0) | 2018 The Abseil Authors |
