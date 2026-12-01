# GreenSense: تشغيل الدمو (Windows / PowerShell)

الهدف: **الحساس يبعت رطوبة ← حد يطلب ري من الأبلكيشن ← الجهاز ينفّذ ويأكد (ACK) ← الأبلكيشن يشوف كل ده لايف.**

## 1) السيرفر (مرة واحدة)

```powershell
cd backend
copy .env.example .env      # واملا FIREBASE_* (تحت)
npm install
```

في `.env` لازم `FIREBASE_PROJECT_ID` و `FIREBASE_CLIENT_EMAIL` و `FIREBASE_PRIVATE_KEY`
(من Firebase Console ← Project settings ← Service accounts ← Generate new private key،
والـ `\n` تفضل مكتوبة زي ما هي). وخلي `ALLOWED_ORIGINS` فيه بورت الفلاتر.

## 2) أول Manager

افتح الأبلكيشن واعمل حساب (أو login). هتدخل **Technician** (قراية بس). بعدين:

```powershell
npm run set-role -- your@email.com manager
```

الدور بيتغير في الأبلكيشن على طول، ومن غير ما تعمل login تاني.

## 3) داتا الدمو والسيرفر

```powershell
npm run seed-demo          # 4 مناطق ري + سينسور على الخريطة + جهاز تجريبي
npm run dev
curl http://localhost:3000/api/health      # {"status":"ok","firestore":"up"}
```

## 4) الجهاز

**أ) من غير ESP32 (محاكاة):**

```powershell
npm run simulate-device                    # لتجربة أسرع: $env:SECONDS_PER_MINUTE=10
```

**ب) ESP32:**
1. في الأبلكيشن: Map ← Add sensor، وحطه مكانه.
2. `npm run create-device -- <nodeId> <zoneId>` واحفظ المفتاح اللي بيطلع (بيظهر مرة واحدة).
3. افتح `firmware/greensense_esp32/greensense_esp32.ino`، وحط الـ WiFi و `API_BASE` (الـ IPv4 بتاع اللابتوب على نفس الشبكة) والمفتاح، وارفع.
4. اسمح لـ Node في Windows Firewall على بورت 3000. الكود ده ما اتجربش على hardware، فجرّبه قبل العرض بوقت.

## سيناريو العرض (دقيقتين)

1. افتح الخريطة: السينسور "Demo sensor" في North Grove، ولونه بيتغير مع كل قراية.
2. اطلب ري لمنطقة North Grove دقيقة واحدة: الحالة pending ← running، والمحاكي (أو الـ LED) يشتغل.
3. بعد دقيقة: done، والمية اللي اتصرفت بتتحسب.
4. اطلب ري لمنطقة مفيهاش جهاز: بعد دقيقتين بيبقى failed (NOT_PICKED_UP). ده الأمان شغال.

## حمايات موجودة

- مين يطلب ري: Manager و Supervisor بس (الـ Security Rules).
- الأمر من 1 لـ 120 دقيقة (الـ Rules)، والـ firmware بيقفل لوحده بعد 45 دقيقة.
- لو محدش استلم الأمر في دقيقتين ← failed. استلمه ومردّش في دقيقة ← failed. فضل شغال أكتر من المدة + 30 ثانية ← failed.
- لسه مفيش إيقاف طوارئ لأمر شغال: الـ Cancel بيوقف الأمر قبل ما الجهاز يبدأ بس.

## مفتاح الدمو

مفتاح الجهاز التجريبي `gs_demo_device_key_001` مكتوب في `simulate-device.js`، يعني معروف. قبل ما تستخدم hardware حقيقي:

```powershell
npm run revoke-device -- dev-demo
```
