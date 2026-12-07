# GreenSense على Firestore: خطوات التشغيل

الداتا بقت **مشتركة لكل الشركة** في Firestore، وكل موظف ليه **دور**:

| الدور | يقدر يعمل إيه |
|---|---|
| **Manager** | كل حاجة، ويغيّر أدوار الموظفين، ويشغّل المحاكي |
| **Supervisor** | يرسم مناطق، ويضيف ويحذف أشجار وسينسورات، ويطلب ري ويلغيه، ويغيّر إعدادات الري |
| **Technician** | يقرا بس (أي حساب جديد بيبدأ كده) |

الصلاحيات دي متطبقة في `firebase/firestore.rules` على سيرفر Firebase، فمحدش يقدر يتخطاها حتى لو عدّل الأبلكيشن.

---

## 1) حط الملفات في المشروع

```
FF/
├── lib/          ← امسح القديم وحط الجديد
├── firebase/     ← جديد: firestore.rules + firebase.json
├── backend/      ← امسح القديم وحط الجديد (من غير MySQL)
└── pubspec.yaml  ← زي ما هو
```

> ⚠️ `backend/.env` القديم فيه باسورد MySQL. مبقاش مستخدم، امسحه وما ترفعهوش على git.

## 2) انشر الـ Security Rules (أهم خطوة)

**من غير الخطوة دي الأبلكيشن هيرفض يقرا الداتا ويشتغل على داتا تجريبية.**

```powershell
npm install -g firebase-tools
firebase login
cd firebase
firebase use greensense-3be52
firebase deploy --only firestore:rules
```

أو من غير الـ terminal: Firebase Console ← Firestore Database ← **Rules**، والصق محتوى `firestore.rules`، ودوس **Publish**.

## 3) Firebase على Windows (لو هتشغّل على Windows مش Chrome)

`firebase_options.dart` متظبط للويب و Android بس:

```powershell
dart pub global activate flutterfire_cli
flutterfire configure --project=greensense-3be52
```

اختار `web` و `windows` و `android`، وهو هيعيد كتابة `lib/firebase_options.dart`.

> دعم FlutterFire لـ Windows لسه محدود. للعرض، **Chrome أضمن**: `flutter run -d chrome`.

## 4) شغّل الأبلكيشن واعمل أول Manager

```powershell
flutter pub get
flutter analyze
flutter run -d chrome
```

اعمل حساب، وهتلاقي في الهيدر جنب الإيميل: **Technician**. بعدين من فولدر `backend`:

```powershell
copy .env.example .env      # واملا FIREBASE_* (Project settings ← Service accounts)
npm install
npm run set-role -- your@email.com manager
```

الهيدر هيتغير لـ **Manager** على طول، من غير ما تعمل login تاني.

## 5) السيرفر والجهاز

```powershell
npm run seed-demo          # 4 مناطق ري + سينسور على الخريطة + جهاز تجريبي
npm run dev                # السيرفر
npm run simulate-device    # في terminal تاني: جهاز ESP32 وهمي
```

التفاصيل في `backend/DEMO.md`.

---

## اختبر كل حاجة

| جرّب | المفروض يحصل |
|---|---|
| حساب جديد | يدخل **Technician** ويشوف الداتا كلها |
| Technician يحاول يضيف شجرة أو يرسم منطقة أو يطلب ري | رسالة تحت: "Only managers and supervisors can …"، ومفيش حاجة تتغير |
| `set-role` لـ supervisor | الهيدر يتغير، ويقدر يرسم ويطلب ري، بس مش يشغّل المحاكي |
| Manager يرسم منطقة على الخريطة | تظهر عند **كل** الموظفين اللي فاتحين الأبلكيشن |
| `simulate-device` شغال | السينسور "Demo sensor" في North Grove، ولونه بيتغير كل 30 ثانية |
| طلب ري لـ North Grove دقيقة | pending ← running ← done، والمية المصروفة تتحسب |
| طلب ري لمنطقة مفيهاش جهاز (والمحاكي مقفول) | بعد دقيقتين: **failed** |
| Manager يشغّل Demo simulation | سينسورات تجريبية وقرايات كل 20 ثانية |
| Technician يفتح أداة الـ Integration | "staff profile found, role: technician" |

## اللي اتغير وممكن تلاحظه

- **الداتا القديمة** اللي تحت `users/{uid}/trees` وغيرها مبقتش بتتقرا، وإحنا بنبدأ من جديد. هي لسه موجودة، وتقدر تمسحها من Firebase Console لو مش محتاجها.
- **التنبيهات والري الأوتوماتيك** لسه بيتحسبوا في الأبلكيشن. الري الأوتوماتيك بيشتغل من جهاز الـ **Manager** بس، عشان مايتكررش لو كذا حد فاتح الأبلكيشن. نقلهم للسيرفر هو الخطوة الجاية.
- **مفيش شاشة لإدارة الأدوار لسه:** استخدم `npm run set-role`، أو غيّر `role` في Firebase Console ← Firestore ← `users`.

## الحد المجاني (Spark)

20,000 كتابة و 50,000 قراية في اليوم. السيرفر محسوب عليه: جهاز واحد بيعمل حوالي 4,500 كتابة في اليوم (القيمة كل 30 ثانية، والسجل كل 10 دقايق، والـ heartbeat كل دقيقة)، والـ polling كل 3 ثواني مش بيكلّف قرايات. المحاكي اللي في الأبلكيشن بيكتب أكتر، فشغّله وقت العرض بس.

## المرحلة 2: الري (المحابس، الجدول، ET)

1. **انشر الـ Rules تاني** (فيها `valves` و `pipes` و `schedules`). أسهل طريقة: انسخ `firebase/firestore.rules.console.txt` كله والصقه في Firebase Console ← Firestore ← Rules ← Publish.
2. **الجدول** بيشتغل في مكانين: جهاز الـ Manager (لو الأبلكيشن مفتوح) والـ backend (كل 15 ثانية). رقم الأمر ثابت لكل ميعاد، فمفيش ري مرتين.
   - توقيت الـ backend من `SCHEDULE_TZ` في `.env` (الافتراضي `Africa/Cairo`).
3. **Stop all valves**: بيلغي كل الأوامر. الـ ESP32 (فيرموير v2) بيسأل كل 5 ثواني وهو فاتح المحبس، فبيقفل خلال 5 ثواني.

| جرّب | المفروض يحصل |
|---|---|
| Layers ← Add valve ← دوس جوه منطقة | يتعمل محبس رمادي |
| دوس على المحبس ← حرّك المدة | "لو رويت": الرطوبة من كام لكام والترات |
| Open valve (والمحاكي شغال) | المحبس يبقى أزرق وينبض، والمنطقة زرقا |
| Draw pipe ← دوس على كذا نقطة ← Save | خط أخضر، ويبقى أزرق لما المحبس يفتح |
| Layers ← Schedules ← New schedule بعد دقيقتين | المنطقة يتكتب عليها "next in 2 min"، وبعدها أمر ري لوحده |
| Layers ← Water need (ET) | المناطق تتلوّن أحمر / برتقالي / أخضر حسب الناقص |
| Layers ← 24-hour replay ← اسحب الشريط | الخريطة ترجع لورا، وعلامات زرقا على أوقات الري |
| Dashboard | كارتين جداد: Water need vs delivered و Today's irrigation |
