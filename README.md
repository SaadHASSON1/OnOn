# OnOn

Always on top لأي نافذة على الماك، من غير ما تطفي SIP.

| الاختصار | شو بيعمل |
|---|---|
| ⌃⌥P | ثبّت / فك تثبيت النافذة الحالية (أو المثبّتة اللي الماوس فوقها) |
| ⌃⌥G | وضع الشبح: النافذة بتصير شفافة والكليك بيمرق من خلالها |
| ⌃⌥H | خبّي / رجّع كل المثبّتات |
| ⌃⌥U | فك تثبيت الكل |
| ⌃⌥V | عوّم الفيديو: بياخد فيديو التاب الحالي (سفاري، كروم، آرك، إيدج، بريف) وبيكمّلو بمشغّل عائم فوق كل شي |
| اختصار لكل تطبيق | بيثبّته فوق، وإذا كان مسكّر بيفتحه وبيثبّته |

على النافذة المثبّتة: الكليك بيجيب النافذة الأصلية لقدّام، والسحب بيحرّكها، والسكرول بيسكرول جوّاتها بدون ما تفتحها، و⌥+سكرول بيغيّر الشفافية، والكليك اليمين بيفتح قائمة OnOn.

Raycast / Alfred / Shortcuts: `open onon://toggle` · `onon://ghost` · `onon://hide` · `onon://unpin-all` · `onon://app?bundle=com.apple.calculator` · `onon://video` · `onon://open?url=…`

## Build
```bash
./build.sh              # build, install to /Applications, launch
./build.sh --no-install
```
Needs macOS 15+, Screen Recording and Accessibility permissions.

`build.sh` signs with a local "OnOn Local Signing" certificate when it is in the keychain, so macOS keeps the permissions across rebuilds.

ليش الفيديو بيصير أسود بالتثبيت العادي؟ المتصفحات بتوقّف رسم الفيديو لما تتغطّى نافذتها كلها. لهيك للفيديو استعمل ⌃⌥V. ومشان يوقّف الفيديو الأصلي ويكمّل من نفس الثانية، فعّل بالمتصفح: View ← Developer ← Allow JavaScript from Apple Events.
