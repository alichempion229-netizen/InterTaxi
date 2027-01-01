# Ҷавобҳо барои Google Play → Data safety

Санаи санҷиш: 29.12.2026. Ҷавобҳо аз рӯи коди барнома навишта шудаанд. Номҳои
англисӣ ҳамон тавр мебошанд, ки дар Play Console ҳастанд.

Дар Play Console: **App content → Data safety**. Масъулияти ҷавобҳо бар дӯши
соҳиби барнома аст, пеш аз фиристодан онҳоро хонед.

## 1. Саволҳои умумӣ

| Савол | Ҷавоб |
|---|---|
| Does your app collect or share any of the required user data types? | **Yes** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** (HTTPS) |
| Account creation methods | **OAuth** (воридшавӣ бо Google) |
| Delete account URL | `https://intertaxi-zarc.onrender.com/delete-account` |
| Do you provide a way for users to request that their data is deleted? | **Yes** |

Privacy policy (саҳифаи дигари App content):
`https://intertaxi-zarc.onrender.com/privacy`

## 2. Намудҳои маълумот

Барои ҳама сатрҳо: **Processed ephemerally: No**.

| Data type | Collected | Shared | Required / Optional | Purposes |
|---|---|---|---|---|
| Location → **Approximate location** | Yes | **Yes** | Optional | App functionality |
| Location → **Precise location** | Yes | **Yes** | Optional | App functionality |
| Personal info → **Name** | Yes | No | Required | App functionality, Account management |
| Personal info → **Email address** | Yes | No | Required | App functionality, Account management |
| Personal info → **User IDs** | Yes | No | Required | App functionality, Account management |
| Personal info → **Phone number** | Yes | No | Required | App functionality, Account management |
| Personal info → **Other info** | Yes | No | Required | App functionality, Account management, Fraud prevention, security, and compliance |
| Financial info → **Other financial info** | Yes | No | Required | App functionality |
| Messages → **Other in-app messages** | Yes | No | Optional | App functionality |
| Photos and videos → **Photos** | Yes | No | Required | App functionality, Fraud prevention, security, and compliance |
| App activity → **In-app search history** | Yes | No | Required | App functionality |
| App activity → **Other user-generated content** | Yes | No | Required | App functionality |
| Device or other IDs → **Device or other IDs** | Yes | No | Required | App functionality |

## 3. Чаро чунин

- **Location, Shared = Yes.** Харитаи мусофир ҷойгиршавии дақиқро ба OSRM
  (`router.project-osrm.org`) мефиристад (`intertaxi/lib/screens/route_screen.dart`).
  OpenStreetMap минтақаи харитаро мебинад. Ин хизматҳо бо мо шартнома надоранд,
  бинобар ин онҳоро «service provider» номида наметавонем. Дар сервери InterTaxi
  ҷойгиршавӣ нигоҳ дошта намешавад. Optional, зеро иҷозатро рад кардан мумкин аст.
- **Open-Meteo** (`api.open-meteo.com`, `intertaxi/lib/services/weather_service.dart`):
  танҳо координатаҳои шаҳри таъинот фиристода мешаванд, на ҷойгиршавии корбар. Нақшаи ройгони он барои истифодаи ғайритиҷоратӣ аст.
- **Other info:** соли таваллуд, ҷинс, намуди ҳуҷҷат, маълумот ва рақами мошин.
- **Photos:** ҳуҷҷат, селфи, аксҳои мошин ва профил. Required, зеро ронанда бе
  ҳуҷҷат кор карда наметавонад. Google барои акси ҳуҷҷат намуди алоҳида надорад.
- **Other financial info:** таърихи даромади ронанда. Google барои ин ҳолат қоидаи
  равшан надорад, ин интихоби эҳтиёткорона аст. Корти бонкӣ гирифта намешавад.
- **Other user-generated content:** эълонҳо, бронҳо, баҳо ва назар, тавсифи посылка, ронандаҳои дӯстдошта, сабаби
  бекор кардани брон, навиштаи мусофир дар бораи чизи дар мошин мондагӣ ва қайди «наомад» (ронандаҳои дигар шумораи онро мебинанд).
  Барои посылка ном ва рақами телефони қабулкунанда (шахси сеюм) низ гирифта
  мешавад ва ба ронанда нишон дода мешавад.
- **In-app search history:** шаҳрҳои «аз куҷо» ва «ба куҷо» ба сервер мераванд.
  Агар мусофир «Хабарам диҳед»-ро пахш кунад, масир то 30 рӯз нигоҳ дошта мешавад
  (пас аз фиристодани хабар нест мешавад).
- **Device or other IDs:** токени огоҳинома ва Firebase installation ID.
- **Shared = No барои дигарон:** Firebase, Render ва анбори файлҳо аз номи мо кор
  мекунанд. Маълумоте, ки корбарон ба якдигар нишон медиҳанд, дар натиҷаи амали
  худи онҳост (эълон ё брон).
- **Шикоят ва блок:** сабаб ва матни шикоят, инчунин кӣ киро блок кардааст, дар
  сервер нигоҳ дошта мешаванд (Other user-generated content; Fraud prevention,
  security, and compliance). Бо ҳазфи ҳисоб нест мешаванд.

## 4. Чизҳое, ки «No» мемонанд

Дар барнома нестанд: реклама, Analytics, Crashlytics, контактҳо, микрофон, SMS,
тақвим, маълумоти саломатӣ, корти бонкӣ, ҷойгиршавӣ дар пасзамина
(background location).

## 5. Пеш аз фиристодан

- Дар Render `DEVELOPER_NAME` ва `SUPPORT_EMAIL` гузоред. Ном бояд бо номи
  таҳиягар дар Play Console як хел бошад.
- Ҳарду саҳифаро дар режими инкогнито кушоед.
- Агар пакет ё хизмати нав илова шавад (масалан, реклама ё Analytics), ин ҷадвал,
  `backend/templates/privacy.html` ва формаро дар Play Console нав кунед.
