# 🎲 DiceUp – Offline-First Ludo Game

**DiceUp** is a cross-platform Ludo game built with Flutter, designed primarily for offline gameplay. It allows players to enjoy classic Ludo against AI opponents or play together using pass-and-play on a single device.

The application includes a configurable game setup, an interactive game engine, local data persistence, match history, statistics, and saved-game recovery. It also contains a separate NestJS backend with authentication-related functionality, providing a foundation for future online features.

> **Current Status:** Offline gameplay is implemented. The backend provides authentication services, but online multiplayer gameplay and Flutter-to-backend integration are not yet implemented.

---

## 📌 Table of Contents

- [Features](#-features)
- [Game Modes](#-game-modes)
- [Game Engine](#-game-engine)
- [Local Data Storage](#-local-data-storage)
- [Backend](#-backend)
- [Technology Stack](#-technology-stack)
- [Getting Started](#-getting-started)
- [Running the Backend](#-running-the-backend-optional)
- [Project Status](#-project-status)
- [Future Enhancements](#-future-enhancements)

---

## ✨ Features

### 🎮 Offline Gameplay
- Play Ludo without an internet connection.
- Play against AI opponents.
- Support for 2–4 players on a single device.
- Configure player names and colours.
- Select AI difficulty.
- Customize supported game rules.
- Resume previously saved games.

### 🧠 Game Engine
The game engine manages the core Ludo gameplay and rule validation, including:

- Dice rolling.
- Legal move validation.
- Token movement.
- Token captures.
- Safe-cell handling.
- Extra turns.
- Winning conditions.

### 📊 Match History & Statistics
- Store completed match records locally.
- Maintain player statistics.
- Access previous game information.
- Preserve application settings.

### 💾 Local Persistence
DiceUp uses SQLite for local data storage.

The application can store:
- Match history.
- Player statistics.
- Application settings.
- In-progress game snapshots.

Saved game states allow the application to offer match recovery when reopened.

No account, internet connection, or backend service is required for offline gameplay.

---

## 🎯 Game Modes

| Game Mode | Description | Status |
|---|---|---|
| Player vs AI | Play against computer-controlled opponents. | Implemented |
| Pass-and-Play | 2–4 players share one device. | Implemented |
| Online Multiplayer | Play with other players over the internet. | Not implemented |

---

## 🧠 Game Engine

DiceUp separates its game logic from the user interface through a dedicated game engine.

The engine is responsible for managing game state and enforcing the supported Ludo rules. This includes dice outcomes, legal moves, token captures, safe cells, extra turns, and victory conditions.

The setup screen allows players to configure their game before starting a match.

---

## 💾 Local Data Storage

SQLite provides persistent local storage through the Flutter application's database layer.

This offline-first approach ensures that essential gameplay features remain available without requiring a remote server.

The application also supports saving in-progress game snapshots, allowing players to resume a match after reopening the application.

---

## 🌐 Backend

DiceUp includes a separate backend built with NestJS.

The backend currently provides:

- User registration.
- Email verification.
- User login.
- Password recovery.
- User profiles.
- Authenticated Socket.IO connections.

### Online Gameplay Status

The backend is currently a foundation for future online functionality.

The following features are not implemented yet:

- Online matchmaking.
- Multiplayer room management.
- Real-time Ludo gameplay.
- Server-side multiplayer game logic.
- Flutter application integration with the backend.

Online play is marked as unavailable in the Flutter application.

---

## 🛠️ Technology Stack

### Mobile Application

| Technology | Purpose |
|---|---|
| Flutter | Cross-platform application development |
| Dart | Application programming language |
| SQLite | Local database |
| sqflite | SQLite integration in Flutter |

### Backend

| Technology | Purpose |
|---|---|
| NestJS | Backend framework |
| Node.js 22 | JavaScript runtime |
| PostgreSQL 16 | Relational database |
| Redis 7 | Backend supporting data store |
| Socket.IO | Real-time communication infrastructure |

---

## 🚀 Getting Started

### Prerequisites

Before running DiceUp, install:

- Flutter SDK.
- Dart SDK (included with Flutter).
- Android Studio, an Android emulator or a physical Android device for Android.
- Visual Studio 2022 with the **Desktop development with C++** workload for Windows.
- Git.

For iOS development, macOS and the required Apple development tools are necessary.

### 1. Clone the Repository

```bash
git clone https://github.com/Iqtedar-Hassan/DiceUp.git
```

```bash
cd DiceUp
```

### 2. Install Dependencies

```bash
flutter pub get
```

### 3. Start a Target Device

You can either:

- Start an Android emulator through Android Studio.
- Connect a physical Android device with USB debugging enabled.
- Use the Windows desktop target on a Windows machine.

Check connected devices:

```bash
flutter devices
```

### 4. Run the Application

```bash
flutter run
```

To run explicitly on Windows desktop:

```bash
flutter run -d windows
```

The application will launch on the selected device.

### 5. Build an APK

To generate an Android APK:

```bash
flutter build apk --release
```

The generated APK will be available at:

```text
build/app/outputs/flutter-apk/app-release.apk
```

To generate a Windows release build:

```bash
flutter build windows --release
```

> **Note:** Although the repository contains a web scaffold, web support should not be assumed because the application's persistence layer uses SQLite through `sqflite`.

---

## ⚙️ Running the Backend (Optional)

The backend is separate from the Flutter offline gameplay application.

### Prerequisites

Install the following:

- Node.js 22
- PostgreSQL 16
- Redis 7

### 1. Navigate to the Backend

```bash
cd backend
```

### 2. Configure Environment Variables

Copy the example environment file:

```bash
copy .env.example .env
```

On Linux or macOS:

```bash
cp .env.example .env
```

Configure the required environment variables in `.env`, including the PostgreSQL database connection and Redis URL.

### 3. Install Dependencies

Use the backend package manager and installation instructions provided in the backend project.

### 4. Start the Backend

Follow the backend's setup guide and API documentation for the exact database migration, development, and production commands.

> The backend setup guide and API documentation contain the authoritative configuration and execution instructions.

---

## 📍 Project Status

| Component | Status |
|---|---|
| Flutter application | Implemented |
| Offline Ludo gameplay | Implemented |
| AI opponents | Implemented |
| Pass-and-play (2–4 players) | Implemented |
| Configurable game setup | Implemented |
| Core Ludo game engine | Implemented |
| SQLite local persistence | Implemented |
| Match history and statistics | Implemented |
| Saved-game recovery | Implemented |
| Backend authentication | Implemented |
| Email verification | Implemented |
| Password recovery | Implemented |
| User profiles | Implemented |
| Authenticated Socket.IO connection | Implemented |
| Online matchmaking | Not implemented |
| Online multiplayer gameplay | Not implemented |
| Flutter-backend integration | Not implemented |

---

## 🔮 Future Enhancements

Potential future development includes:

- Online multiplayer gameplay.
- Real-time matchmaking.
- Private multiplayer rooms.
- Player invitations.
- Integration between the Flutter application and backend.
- Server-authoritative game state validation.
- Online match history and player statistics.

---

## 🎓 Project Purpose

DiceUp is a software development project focused on building an interactive Ludo gaming experience while applying mobile application development, game logic design, local database management, and backend development concepts.

The project emphasizes offline accessibility, modular game logic, persistent data storage, and a foundation for future online multiplayer capabilities.

---

## 👨‍💻 Developer

**Iqtedar Hassan**

Software Engineering Student  
Riphah International University

GitHub: [Iqtedar-Hassan](https://github.com/Iqtedar-Hassan)

---

⭐ If you find this project interesting, consider giving the repository a star!