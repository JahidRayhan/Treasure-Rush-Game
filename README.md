# 🏴‍☠️ Treasure Rush

### A Multiplayer Roblox Treasure-Hunting Game

Treasure Rush is a multiplayer Roblox game built with **Luau**, featuring coin collection, treasure chests, player progression, purchasable upgrades, cosmetic items, daily rewards, and competitive leaderboards.

The project focuses on modular game architecture, server-authoritative gameplay, secure multiplayer communication, reliable player-data persistence, and responsive user interfaces.

**Developer:** [Md. Jahid Rayhan](https://github.com/JahidRayhan)

**Repository:** [JahidRayhan/Treasure-Rush-Game](https://github.com/JahidRayhan/Treasure-Rush-Game)

---

## 🎮 Game Features

### Gameplay
- **Coin Collection:** Explore the world and collect coins to increase your in-game currency.
- **Treasure Chests:** Discover and open treasure chests with server-generated rewards.
- **Player Progression:** Earn rewards and develop your character through upgrades.
- **Upgrade Shop:** Purchase speed and jump upgrades using collected coins.
- **Cosmetics:** Unlock and equip cosmetic items.
- **Daily Rewards:** Claim daily rewards with a consecutive-day streak system.
- **Leaderboards:** Compete with other players based on total coins collected.
- **World Exploration:** Discover checkpoints, moving platforms, obstacles, and additional island areas.

### Technical Features
- Modular client-server architecture.
- Server-authoritative gameplay and reward calculations.
- Remote-event validation and rate limiting.
- Persistent player profiles using Roblox DataStoreService.
- Session locking to prevent conflicting player-data writes.
- Data validation, migration, and recovery safeguards.
- Responsive, programmatically generated UI.
- Automated headless Luau tests using Lune.
- Code formatting, linting, and CI validation.

---

## 🛠️ Technology Stack

| Technology | Purpose |
|---|---|
| Roblox Studio | Game development and world building |
| Luau | Game scripting |
| Rojo | Filesystem-based Roblox development |
| Rokit | Development toolchain management |
| Wally | Package management |
| Lune | Standalone Luau testing |
| Selene | Luau linting |
| StyLua | Code formatting |
| Git & GitHub | Version control |
| GitHub Actions | Automated CI checks |
| DataStoreService | Persistent player data |
| OrderedDataStore | Competitive leaderboards |

---

## 🏗️ Architecture

Treasure Rush follows a modular architecture that separates client controllers, shared modules, and server services.

```text
Treasure-Rush-Game/
│
├── .github/
│   └── workflows/          # CI workflows
│
├── assets/                 # Game assets
│
├── docs/
│   ├── architecture.md     # System architecture
│   ├── security.md         # Security design
│   └── testing.md          # Testing documentation
│
├── src/
│   ├── client/
│   │   ├── Controllers/    # Client-side controllers
│   │   ├── UI/             # UI components
│   │   └── Util/           # Client utilities
│   │
│   ├── server/
│   │   ├── Services/       # Gameplay and data services
│   │   └── Security/       # Validation and rate limiting
│   │
│   └── shared/
│       ├── Config/         # Shared configurations
│       ├── Util/           # Reusable utility modules
│       ├── Types.luau      # Shared type definitions
│       └── Net.luau        # Remote registry
│
├── tests/                  # Automated Luau tests
│
├── default.project.json   # Rojo project configuration
├── rokit.toml              # Toolchain configuration
├── selene.toml             # Linter configuration
├── stylua.toml             # Formatter configuration
└── wally.toml              # Package configuration
```

### System Architecture

```mermaid
flowchart TD
    A[Roblox Player] --> B[Client Controllers]
    B --> C[UI Components]
    B --> D[Shared Network Registry]

    D --> E[Server Services]
    E --> F[Security Validation]
    F --> G[Gameplay Logic]

    G --> H[Player Data Service]
    H --> I[Roblox DataStore]

    G --> J[Coins and Chests]
    G --> K[Shop and Cosmetics]
    G --> L[Daily Rewards]
    G --> M[Leaderboards]
```

### Architectural Principles

**1. Separation of responsibilities**

Client controllers handle player-facing interactions and presentation, while server services own gameplay logic and authoritative state changes.

**2. Shared modules**

Common types, configurations, networking utilities, and pure business logic are organized into shared modules.

**3. Service lifecycle**

Services and controllers use a consistent initialization lifecycle with `Init` and `Start` methods.

**4. Server authority**

The client sends interaction requests, but the server validates requests and determines rewards, costs, ownership, and progression.

---

## 🔐 Security and Data Integrity

Security is an important part of the game's architecture.

### Server-side validation
- Validate remote arguments before processing requests.
- Apply per-remote rate limits.
- Verify player proximity to collectible objects.
- Validate item ownership and available currency.
- Calculate rewards and prices on the server.
- Prevent duplicate and unauthorized reward claims.

### Player Data Persistence

Player data is managed centrally through `PlayerDataService`.

The persistence system includes:

- DataStore-based player profiles.
- Session locking using `UpdateAsync`.
- Data migration and default-value merging.
- Validation of loaded and modified player data.
- Retry handling with exponential backoff.
- Periodic autosaving.
- Controlled session shutdown and lock release.

Only `PlayerDataService` communicates directly with the player DataStore. Other gameplay services modify player data through its update interface.

For additional implementation details, see [docs/security.md](docs/security.md) and [docs/architecture.md](docs/architecture.md).

---

## 🧪 Testing and Code Quality

The project includes a standalone Luau testing setup powered by Lune.

Tests can run without opening Roblox Studio.

### Current test coverage

- Rate limiting
- Remote argument validation
- Retry logic
- Player data schema validation
- Daily reward streak calculations
- Session-lock logic
- Shop calculations
- Weighted treasure reward generation
- Coin validation

### Run Tests

```bash
lune run tests/run.luau
```

### Code Formatting

```bash
stylua src tests
```

### Static Analysis

```bash
selene generate-roblox-std
selene src
```

### CI

GitHub Actions provides automated checks, including code-format validation.

See [docs/testing.md](docs/testing.md) for the testing approach and additional details.

---

## 🚀 Getting Started

### Prerequisites

- Roblox Studio
- Git
- Rokit
- Rojo Studio plugin

### 1. Clone the repository

```bash
git clone https://github.com/JahidRayhan/Treasure-Rush-Game.git

cd Treasure-Rush-Game
```

### 2. Install development tools

```bash
rokit install
```

This installs the project's pinned development tools, including Rojo, Wally, Selene, StyLua, and Lune.

### 3. Build the Roblox place file

```bash
rojo build -o TreasureRush.rbxl
```

This generates a Roblox place file from the Rojo project configuration.

### 4. Open the project in Roblox Studio

Open the generated `TreasureRush.rbxl` file in Roblox Studio.

The game world, including Workspace and Lighting, is authored in Studio and maintained separately from the filesystem-managed Luau source.

### 5. Live development with Rojo

Alternatively, open a Studio place and start:

```bash
rojo serve
```

Connect using the Rojo Studio plugin to synchronize source changes during development.

**Note:** The project intentionally ignores unknown Workspace and Lighting instances during synchronization to preserve the Studio-authored world.

---

## 📚 Documentation

Additional technical documentation is available in the repository:

| Document | Description |
|---|---|
| [Architecture](docs/architecture.md) | System architecture, lifecycle, networking, and persistence |
| [Security](docs/security.md) | Threat model, remote validation, rate limiting, and data integrity |
| [Testing](docs/testing.md) | Automated testing setup, current test coverage, and testing guidelines |

---

## 🎯 Project Goals

Treasure Rush was developed to explore and demonstrate practical game-development and software-engineering concepts, including:

- Multiplayer game architecture.
- Luau programming and modular code organization.
- Client-server communication.
- Server-side security and validation.
- Reliable player-data management.
- Automated testing and development tooling.
- Game UI architecture and responsive layouts.
- Version control and continuous integration.

The project combines gameplay development with software engineering practices to create a maintainable and extensible Roblox experience.

---

## 👨‍💻 Developer

**Md. Jahid Rayhan**

- GitHub: [@JahidRayhan](https://github.com/JahidRayhan)
- Project Repository: [Treasure Rush](https://github.com/JahidRayhan/Treasure-Rush-Game)
- LinkedIn: [Jahid Rayhan](https://www.linkedin.com/in/jahid-rayhan-6b755a398)

---

*Built with Luau, Roblox Studio, and a focus on secure and maintainable game development.*
