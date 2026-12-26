Google Play 제출용 아이콘 폴더입니다.

- `google-play-icon-512.png`
- 규격: 512x512 PNG
- 색상 포맷: 32-bit (`RGBA`)
- 파일 크기: 2,299 bytes

생성 기준:

- Android 실제 런처 아이콘과 동일한 시각 구성
- 배경색: `#2196F3`
- 전경: 중앙 흰색 버스 아이콘
- 플레이스토어 제출 규격에 맞춘 512x512 PNG

참고 소스:

- `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml`
- `android/app/src/main/res/drawable/ic_launcher_foreground.xml`
- `android/app/src/main/res/values/colors.xml`

필요 시 이 파일을 Play Console의 앱 아이콘으로 업로드하면 됩니다.

## 스토어 스크린샷과 설명

- `screenshots/01~07_*.png`: 휴대전화 스크린샷 (1080x1920, 24-bit PNG, 알파 없음). 번호 순서대로 올리면 상단 노선이 이어진다.
- `listing_ko.md`: 앱 이름, 간단한 설명, 자세한 설명.
- `resize.jpg`: 그래픽 이미지 (1024x500).
- `store_screenshots.html`: 이미지 원본. `?s=1`~`?s=7`을 1080x1920 창으로 캡처하면 다시 만들 수 있다.
- `raw/`: 에뮬레이터 위치를 대구역과 대구역앞 정류장으로 두고 찍은 `1.0.4+78` 디버그 빌드의 실제 화면. 상태바만 가렸다.
