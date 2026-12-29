// Copy and shots from houwert.dev's Zephyr page (src/data/zephyr.ts); keep the two in step.

export const REPO_URL = "https://github.com/DouweBos/Zephyr";

export interface Shot {
  title: string;
  caption: string;
  width: number;
  height: number;
  light: string;
  dark: string;
}

export const meta = {
  tagline: "Train like a pro, whatever the weather.",
  description:
    "Zephyr is a cycling coach for the Mac, with an iPhone app for planning and as your ride's companion. It builds a training plan with no end date and no event to aim at, adds strength work, moves sessions round the weather, and rides indoors on a smart trainer through an island of its own.",
  requirements: "macOS 15 or later · iPhone with iOS 18 or later",
  problem: {
    title: "Most plans end on race day. Most riders don't have one.",
    body: "Training plans usually count down to an event: twelve weeks, a taper, done. If you just want to keep getting stronger, you're left picking workouts yourself and starting over every time a week falls apart. Zephyr plans the way pros train between races: rolling base, build and recovery weeks that keep going, and that re-plan themselves when you miss a day, ride extra or feel flat.",
  },
  proof: [
    "A plan with no end date",
    "Strength sessions planned in, not bolted on",
    "Outdoor sessions checked against the forecast",
    "Indoor rides in a 3D world on your trainer",
  ],
  steps: [
    {
      title: "Tell it how you ride",
      body: "Pick a focus (all-round, climbing, sprint or endurance), your weekly hours, the days you can ride, your equipment and whether you have a smart trainer.",
    },
    {
      title: "Bring your rides",
      body: "Connect Strava, Garmin or intervals.icu. Zephyr reads your history to work out your fitness and an FTP estimate, so there's no test to start with.",
    },
    {
      title: "Ride today's session",
      body: "Outside with targets and cues, or inside on the trainer in ERG mode. If the forecast rules out the ride, swap it with one tap.",
    },
    {
      title: "Let the plan keep up",
      body: "Missed a session, rode more, or slept badly? The rest of the week shifts to match, and every swap can be undone.",
    },
  ],
};

export const features = [
  {
    title: "A plan that keeps going",
    description:
      "Four-week cycles of base, build and recovery that nudge your load up each time round, from planner rules written up with the sports-science evidence behind them.",
  },
  {
    title: "Strength for cyclists",
    description:
      "Squats, deadlifts, lunges, step-ups, core and plyometrics, in gym, home and no-equipment versions. Foundation work in base weeks, maintenance in build weeks, logged as sets, reps and weight and counted toward fatigue.",
  },
  {
    title: "Swaps for the weather",
    description:
      "Each outdoor session is checked against your limits for rain, wind, cold and heat. When it fails, ride it indoors, do a strength session of similar load, or move it to a drier day.",
  },
  {
    title: "Readiness, with reasons",
    description:
      "A daily score from your training load, a quick morning check-in and, if you allow it on iPhone, HRV, resting heart rate and sleep from Health. It shows the reasons behind the number.",
  },
];

export const capabilities = [
  {
    title: "Connections",
    description:
      "Strava, Garmin and intervals.icu import your rides, and the coming week's workouts go out as the plan changes. On the Mac, .zwo files are kept in step in Zwift's workouts folder.",
  },
  {
    title: "Plan in your calendar",
    description:
      "Keep the planned sessions in a calendar of their own, so training sits next to the rest of your week.",
  },
  {
    title: "A Garmin Edge as a remote",
    description:
      "With the Zephyr Connect IQ app on an Edge 840, the bars control the indoor ride, Zwift, music and the Apple TV, and can swap today's ride for strength.",
  },
  {
    title: "An assistant on your Mac",
    description:
      "Claude beside every screen, reading your plan, rides and form through Zephyr's own tools. It runs on a Claude account you add to Zephyr, never through Zephyr's server.",
  },
  {
    title: "Several riders, one Mac",
    description:
      "Each rider has their own account, plan, rides, FTP and settings. Zephyr asks who's riding when it opens, and the trainer is shared.",
  },
  {
    title: "Updates itself",
    description: "The Mac app checks for signed, notarized updates. The iPhone app ships through TestFlight.",
  },
];

export const sections = [
  {
    id: "plan",
    eyebrow: "Plan",
    title: "Pro-style training, without a race to aim at",
    body: "Zephyr lays out the weeks the way a coach would between races: endurance, tempo, threshold, VO2max and sprint sessions weighted to your focus, rest on the days you can't ride, and strength sessions planned into the week. Every session has an outdoor version with ranges and cues and an indoor ERG version.",
    points: [
      "Base, build and recovery weeks that repeat",
      "Re-plans when you miss, add or feel tired",
      "Outdoor and indoor versions of every session",
      "The same plan on your Mac, iPhone and in the browser",
    ],
  },
  {
    id: "progress",
    eyebrow: "Progress",
    title: "See your fitness, and where the plan takes it",
    body: "Every ride adds to fitness, fatigue and form, from power when you have it and heart rate when you don't. The chart carries on past today along the plan, so you can see what the next weeks should do before you ride them.",
    points: [
      "Fitness (42-day), fatigue (7-day) and form",
      "Power-based load, with a heart-rate fallback",
      "A forecast drawn from the plan you have",
    ],
  },
  {
    id: "ride",
    eyebrow: "Zephyr Ride",
    title: "Ride indoors through an island of its own",
    body: "Pair a smart trainer over Bluetooth and ride Zephyr World: one island of polders, hills, a mountain pass and coast, plus islands for the Ventoux from Bédoin, Alpe d'Huez, the Stelvio and the Koppenberg. Ride free and pick each turn, follow a named loop, or ride today's workout matched to a route with its intervals on the climbs. The trainer runs in ERG or SIM.",
    points: [
      "Group rides, group workouts and races against bots",
      "Pace partners to sit in with",
      "Import a GPX file or draw a route on the map",
      "Timed segments, with your PRs as a ghost",
    ],
  },
  {
    id: "eftp",
    eyebrow: "eFTP",
    title: "No FTP tests",
    body: "Zephyr estimates your FTP from your best efforts of the last 90 days, fitting a power curve instead of asking for a 20-minute test. Your zones follow it, and it shows a range for where the plan should take it.",
    points: ["Estimated from rides you already do", "Zones update with it", "A prediction with a range, not a promise"],
  },
];

export const faq = [
  {
    q: "When can I get it?",
    a: "Zephyr hasn't had its first release yet. When it does, the Mac download will be on this page; the iPhone app follows on TestFlight.",
  },
  {
    q: "Do I need an event to train for?",
    a: "No. That's the point. You pick a focus and the hours you have, and the plan keeps building from there.",
  },
  {
    q: "Do I need a smart trainer?",
    a: "No. Every session has an outdoor version. A trainer adds ERG rides, Zephyr Ride, and the option to take a rained-out session indoors.",
  },
  {
    q: "Which Claude account does the assistant use?",
    a: "One you add in Zephyr. It keeps its own login and never uses the account your terminal or another app is signed in with. Nothing it does goes through Zephyr's server.",
  },
  {
    q: "Does it need the iPhone?",
    a: "The Mac app works on its own. The iPhone app plans and logs on the go, reads Health for readiness, and is the companion while the Mac rides: the live map, numbers and controls.",
  },
];

export const rideShot: Shot = {
  title: "Zephyr Ride",
  caption: "The finish straight in the polder, from the chase camera.",
  width: 640,
  height: 360,
  light: "/shots/ride-finish.webp",
  dark: "/shots/ride-finish.webp",
};

export const companionShot: Shot = {
  title: "The iPhone companion",
  caption: "The ride live on the iPhone: power, the group, the interval and the next turn.",
  width: 390,
  height: 860,
  light: "/shots/companion.png",
  dark: "/shots/companion.png",
};

export const shots: Record<string, Shot> = {
  progress: {
    title: "Fitness and form",
    caption: "Fitness, fatigue and form over the last months, with the dashed forecast the plan points to.",
    width: 1344,
    height: 674,
    light: "/shots/fitness-forecast@light.png",
    dark: "/shots/fitness-forecast@dark.png",
  },
  ride: {
    title: "The Koppenberg",
    caption: "Up the Koppenberg's cobbles, with the crowd at the verge.",
    width: 640,
    height: 360,
    light: "/shots/ride-cobbles.webp",
    dark: "/shots/ride-cobbles.webp",
  },
  eftp: {
    title: "eFTP",
    caption: "eFTP stepping up over the season, and the range it should reach if you ride the plan.",
    width: 1344,
    height: 630,
    light: "/shots/ftp-prediction@light.png",
    dark: "/shots/ftp-prediction@dark.png",
  },
};
