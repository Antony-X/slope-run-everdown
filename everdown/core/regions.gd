class_name Regions
## Each region looks different AND plays different. sky.gd blends the colours into the shader globals (linear colour).
const LIST := [
	{"title": "Neon Reef",   "up": Color("05060f"), "mid": Color("141a4a"), "down": Color("7a2bd6"), "face": Color("070a18"), "line": Color("2f7bff"), "edge": Color("36e0ff"), "alt": Color("ff3fb4"), "haze": 0.0016, "gravity": 1.0,  "ridge": 0.3, "stars": 1.0},
	{"title": "Sunrise",     "up": Color("2b4c8c"), "mid": Color("ffb27a"), "down": Color("ffe3bd"), "face": Color("2a2348"), "line": Color("8d6bd0"), "edge": Color("fff0cf"), "alt": Color("ff6f61"), "haze": 0.00125, "gravity": 0.72, "ridge": 0.2, "stars": 0.0},
	{"title": "The Deep",    "up": Color("7fe3d6"), "mid": Color("0d6f86"), "down": Color("021826"), "face": Color("04222f"), "line": Color("1c8f9c"), "edge": Color("8dffe0"), "alt": Color("ffd166"), "haze": 0.0026, "gravity": 0.9,  "ridge": 0.15, "stars": 0.0},
	{"title": "Ember Fall",  "up": Color("120406"), "mid": Color("4a0f14"), "down": Color("ff6a1f"), "face": Color("140607"), "line": Color("c2331a"), "edge": Color("ffb347"), "alt": Color("ff2e63"), "haze": 0.0019, "gravity": 1.3,  "ridge": 0.45, "stars": 0.4},
	{"title": "Aurora",      "up": Color("02030a"), "mid": Color("0b2b3a"), "down": Color("1fd6a0"), "face": Color("050d14"), "line": Color("1f9e8f"), "edge": Color("9dffcb"), "alt": Color("b388ff"), "haze": 0.0014, "gravity": 0.85, "ridge": 0.5, "stars": 1.0},
]
const DEPTH := 2200.0        ## metres of falling per region
