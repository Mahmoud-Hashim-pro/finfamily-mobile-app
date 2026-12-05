# FinFamily Mobile App 👨‍👩‍👧‍👦💳

**FinFamily** is Egypt's first digital financial-literacy mobile platform empowering parents with smart financial oversight and giving children (ages 6–15) their first simulated open-loop **Meeza Card**, missions, savings goals, and gamified financial education — built for **both Android & iOS (iPhone/iPad)**.

Built with **Flutter & Dart**, connecting directly to the production **FastAPI + PostgreSQL** backend.

---

## 🌟 Key Features

### 👪 Parent Portal
* **Family Dashboard**: Real-time family overview, interactive balance/savings charts (`fl_chart`), smart family insights banner, tappable family code, and per-child transaction statements.
* **Insights, Activity & Audit Hub**: Dedicated 3-tab hub wired to `/family/insights`, `/family/activity`, and `/audit-logs`.
* **Notifications Center**: Live in-app notifications feed + native Android/iOS local push alerts for approvals, chores, card actions, and security notices.
* **Smart Allowance**: Instant one-tap disbursements with cryptographic idempotency protection and horizontally scrollable multi-child selector.
* **Granular Spending Limits**: Daily, weekly, and monthly limits per child with full category restrictions (Gaming, Food, Groceries, Shopping, Entertainment, Education, Books, Sports, Electronics, Toys, etc.).
* **Card Controls**: Instant freeze, unfreeze, card replacement, and PIN reset.
* **Approvals Hub**: Approve or reject chore submissions (with custom rejection note), reward redemptions, and over-limit card purchases.
* **Security & Settings Hub**: TOTP 2FA with scannable **QR Code**, remaining recovery codes tracker, Change/Set Password, **Biometric App Lock (Fingerprint / Face ID)**, **Dark Mode**, Privacy Policy & Terms of Service, and Account Deletion.
* **AI Parent Coach**: Safe financial parenting assistant with structured error recovery and PII redaction.

### 🧒 Child Experience
* **Child Home**: Dynamic greeting, real actionable challenge card, notifications bell, level/XP progress, and streaks.
* **Interactive Meeza Card**: 3D flip card with customizable **card color themes** (`PATCH /wallet/me/card-theme`), POS purchase simulator with idempotency, real decline reasons, and filterable dated transaction logs.
* **Wallet & Piggy Bank**: Interactive `fl_chart` spending breakdown donut chart, savings overview, and savings goals with ETA & AI tips.
* **Missions & Rewards**: Complete chores, submit proofs, and request reward redemptions.
* **Learn & 11 Multi-Question Mini-Games**: 6 financial literacy lessons + 11 interactive multi-question quizzes verified against the server answer key, awarding XP, coins, badges, and Perfect Day Bonus.
* **AI Kid Coach & Sibling Leaderboard**: Safe bilingual buddy + family XP rankings.

---

## 📱 Cross-Platform Support (Android & iOS)
* **Android**: Custom adaptive FinFamily launcher icon, native deep-navy launch splash, R8/ProGuard shrinking, signed APK + Google Play App Bundle (`.aab`), and Android 8+ in-app update verification.
* **iOS (iPhone & iPad)**: Full `AppIcon.appiconset` (all Apple sizes), native `#02102E` `LaunchScreen.storyboard`, `Info.plist` with Face ID / Camera / Photo permissions, strict App Transport Security (HTTPS-only), and automated macOS Xcode CI verification.

---

## 🚀 Getting Started

```bash
git clone https://github.com/Mahmoud-Hashim-pro/finfamily-mobile-app.git
cd finfamily-mobile-app
flutter pub get
flutter run
```

Default live API URL (`lib/config/api_config.dart`):
```dart
static const String baseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://finfamily-backend.vercel.app/api',
);
```
Override for local emulator development via `--dart-define=API_BASE_URL=http://10.0.2.2:8000/api`.
