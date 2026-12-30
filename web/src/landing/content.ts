// Copy and shots shared with houwert.dev's Zephyr page (src/data/zephyr.ts); keep the two in step.

export const REPO_URL = "https://github.com/DouweBos/Zephyr";
export const APP_URL = "/app/";
export const SIGN_IN_URL = "/app/sign-in";
export const SAMPLE_PLANS_URL = "/app/sample-plans";
export const SCIENCE_URL = "/science/";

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
    "A cycling coach for the Mac, iPhone and the web that plans like a pro's coach between races: no end date, strength work built in, sessions that move round the forecast, and every rule backed by the research it came from. Indoors, you ride your smart trainer through Aeolia, an island of its own.",
  requirements: "macOS 15 or later · iPhone with iOS 18 or later",
  problem: {
    title: "Most plans end on race day. Most riders don't have one.",
    body: "Training plans usually count down to an event: twelve weeks, a taper, done. If you just want to keep getting stronger, you're left picking workouts yourself and starting over every time a week falls apart. Zephyr plans the way pros train between races: rolling base, build and recovery weeks that keep going, and that re-plan themselves when you miss a day, ride extra or feel flat.",
  },
  proof: [
    "A plan with no end date that re-plans itself",
    "Strength sessions planned in, not bolted on",
    "Outdoor sessions checked against the forecast",
    "Indoor rides through a 3D island, on your trainer",
    "Every training rule cites its research",
    "Mac, iPhone and the web, on one account",
  ],
  steps: [
    {
      title: "Tell it how you ride",
      body: "Pick a focus (all-round, climbing, sprint, endurance, or an on-ramp if you're new or coming back), your weekly hours, the days you can ride, your equipment and whether you have a smart trainer.",
    },
    {
      title: "Bring your rides",
      body: "Connect Strava, Garmin, Zwift or intervals.icu. Zephyr reads your history to work out your fitness and an FTP estimate, so there's no test to start with.",
    },
    {
      title: "Ride today's session",
      body: "Outside with targets and cues, inside on the trainer in ERG mode, or through Aeolia in Zephyr Ride. If the forecast rules the ride out, swap it with one tap.",
    },
    {
      title: "Let the plan keep up",
      body: "Missed a session, rode more, or slept badly? The rest of the week shifts to match, and every change can be undone.",
    },
  ],
};

export interface Section {
  id: string;
  eyebrow: string;
  title: string;
  body: string;
  points: string[];
}

/** The feature tour, each beside the real screen it describes (`shots`, by id). */
export const sections: Section[] = [
  {
    id: "today",
    eyebrow: "Today",
    title: "One screen for the day ahead",
    body: "Readiness from your training load and a ten-second check-in, today's session with an outdoor and an indoor version, and the week's weather. When Saturday's long ride meets an 83% chance of rain, Zephyr offers it on the trainer, or a strength session of similar load instead.",
    points: [
      "Readiness with its reasons, never a black box",
      "Weather swaps: indoors, strength or a drier day",
      "Another workout like this, when you want a change",
      "HRV, resting heart rate and sleep from Health, if you allow it",
    ],
  },
  {
    id: "plan",
    eyebrow: "Plan",
    title: "Pro-style training, without a race to aim at",
    body: "Four-week cycles of base, build and recovery that nudge your load up each time round, with endurance, tempo, threshold, VO2max and sprint sessions weighted to your focus and strength sessions planned into the week. Zephyr's server plans for every device, so the Mac, iPhone and web always show the same week, and the apps keep a copy for riding offline.",
    points: [
      "Base, build and recovery weeks that repeat",
      "Re-plans when you miss, add or feel tired",
      "Strength for cyclists: gym, home or no equipment",
      "The plan in your calendar, if you like",
    ],
  },
  {
    id: "progress",
    eyebrow: "Progress",
    title: "See your fitness, and where the plan takes it",
    body: "Every ride adds to fitness, fatigue and form, from power when you have it and heart rate when you don't. The chart carries on past today along the plan, eFTP comes from your power curve without a test, and levels, badges and a plan streak reward riding the plan, rest days included.",
    points: [
      "Fitness, fatigue and form with a forecast",
      "eFTP from a critical-power fit, zones that follow",
      "Where your FTP is heading, as an honest range",
      "Rewards for riding to plan, never for riding more",
    ],
  },
  {
    id: "ride",
    eyebrow: "Zephyr Ride",
    title: "Ride indoors through an island of its own",
    body: "Pair a smart trainer over Bluetooth and ride Aeolia: polders and dykes, hedgerow hills, a mountain pass, cliffs, vineyards and harbour towns where boats rock at the quay and gulls wheel overhead. Islands of their own hold the Ventoux, Alpe d'Huez, the Stelvio and the Koppenberg. Ride free, follow a route, or ride today's workout matched to a route with its intervals on the climbs, in ERG or SIM.",
    points: [
      "Group rides, group workouts and races, on a weekly calendar",
      "Pace partners, sprints and climbs with your PRs as a ghost",
      "Import a GPX file or draw a route on the map",
      "The iPhone as companion: live map, numbers and controls",
    ],
  },
  {
    id: "assistant",
    eyebrow: "Assistant",
    title: "Ask your coach",
    body: "Claude sits beside every screen on the Mac, and in a sheet on the iPhone. It reads your plan, rides, fitness and the library through Zephyr's own tools, and changes the plan only through Zephyr's planner, so every change follows the same rules and can be undone.",
    points: [
      "Why did my plan change? What should I do today?",
      "Moves, swaps and easing, through the planner's rules",
      "Runs on a Claude account you add, never Zephyr's server",
    ],
  },
  {
    id: "library",
    eyebrow: "Library",
    title: "More than 250 workouts, and your own",
    body: "From easy spins to sprints, each workout scales to the time you have and comes in your watts. Build your own in a short notation with a live preview, or import .zwo, .erg, .mrc and .fit files, and send the week's sessions to Garmin, Zwift and intervals.icu.",
    points: [
      "An outdoor and an indoor version of every session",
      "Your own workouts, swapped into the plan",
      "Sent ahead to your devices as the plan changes",
    ],
  },
];

export const capabilities = [
  {
    title: "Connections",
    description:
      "Strava, Garmin, Zwift and intervals.icu import your rides, and the coming week's workouts go out as the plan changes. On the Mac, .zwo files are kept in step in Zwift's workouts folder.",
  },
  {
    title: "A Garmin Edge as a remote",
    description:
      "With the Zephyr Connect IQ app on an Edge 840, the bars control the indoor ride, Zwift, music and the Apple TV, and can swap today's ride for strength.",
  },
  {
    title: "The Garage",
    description:
      "Dress your rider: kit designs, sponsors, paints, wheels and hair, some unlocked as you level up. Looks only; nothing makes you faster.",
  },
  {
    title: "Smart fans and sensors",
    description:
      "Pair a power meter beside the trainer and Zephyr matches the trainer to it. A KICKR Headwind can follow your speed or heart rate.",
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

export interface Platform {
  name: string;
  coming?: boolean;
  label: string;
  body: string;
  link?: { label: string; href: string };
}

export const platforms: Platform[] = [
  {
    name: "Web",
    label: "Open now",
    body: "Today, the plan, progress and the library from any browser, on the same account. Browse the sample plans and workouts signed out.",
    link: { label: "Open Zephyr for web", href: APP_URL },
  },
  {
    name: "Mac",
    label: "The lead app",
    body: "Plans, progress and the library, Zephyr Ride on your smart trainer, the assistant and the Edge remote.",
  },
  {
    name: "iPhone",
    label: "Planning and companion",
    body: "Plans and logs on the go, reads Health for readiness, and is the companion while the Mac rides: the live map, numbers, controls and a Live Activity.",
  },
  {
    name: "Riding on iPhone and web",
    coming: true,
    label: "Coming",
    body: "The ride engine already draws Aeolia in the browser. Riding from Zephyr for web, and on the iPhone, is in progress.",
  },
];

export const faq = [
  {
    q: "When can I get it?",
    a: "Zephyr for web is open now: sign in and it builds your plan. The Mac app hasn't had its first release yet; when it does, the download will be on this page, and the iPhone app follows on TestFlight.",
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
    q: "Where do the training rules come from?",
    a: "Each rule in Zephyr's planner is written up with the studies behind it, and graded. Where a number is coaching convention rather than evidence, it says so. The science page lists them.",
  },
  {
    q: "Which Claude account does the assistant use?",
    a: "One you add in Zephyr. It keeps its own login and never uses the account your terminal or another app is signed in with. Nothing it does goes through Zephyr's server.",
  },
  {
    q: "Does it need the iPhone?",
    a: "The Mac app works on its own. The iPhone app plans and logs on the go, reads Health for readiness, and is the companion while the Mac rides.",
  },
];

// Real captures: the Mac app in its mock mode (a fixture rider, no network) and stills from the ride engine.
const themed = (name: string, width = 1280, height = 820) => ({
  width,
  height,
  light: `/shots/${name}-light.webp`,
  dark: `/shots/${name}-dark.webp`,
});
const single = (file: string, width: number, height: number) => ({
  width,
  height,
  light: `/shots/${file}`,
  dark: `/shots/${file}`,
});

export const heroShot: Shot = {
  title: "Zephyr Ride",
  caption: "The Harbour Crit's sprint along Havenmouth's quay, with the group and the crowd at the barriers.",
  ...single("ride-harbour.webp", 1600, 900),
};

export const companionShot: Shot = {
  title: "The iPhone companion",
  caption: "The ride live on the iPhone: power, the group, the interval and the next turn.",
  ...single("companion.png", 390, 860),
};

export const shots: Record<string, Shot> = {
  today: {
    title: "Today",
    caption: "Readiness and the morning check-in, today's session, and a rainy Saturday's swaps.",
    ...themed("today"),
  },
  plan: {
    title: "Plan",
    caption: "A base week: a ramp test done, sweet spot on Thursday, foundation strength and a long hilly ride.",
    ...themed("plan"),
  },
  progress: {
    title: "Progress",
    caption: "Level and badges, fitness and form with the plan's forecast dashed, and the power curve behind eFTP.",
    ...themed("progress"),
  },
  ride: {
    title: "Havenmouth from the drone camera",
    caption: "The bunch along Havenmouth's quay, from one of Zephyr Ride's six cameras.",
    ...single("ride-drone.webp", 1600, 900),
  },
  assistant: {
    title: "The assistant",
    caption: "Claude docked beside the plan, with questions to start from.",
    ...themed("assistant"),
  },
  library: {
    title: "Library",
    caption: "The workout library, filtered by kind, each with its profile.",
    ...themed("library"),
  },
};

/** Aeolia at the rider's eye. */
export const worldShots: Shot[] = [
  { title: "Havenmouth", caption: "The quay at golden hour.", ...single("world-harbour.webp", 1280, 720) },
  { title: "The polder", caption: "Red cycle lanes, poplars and ditches.", ...single("world-polder.webp", 1280, 720) },
  { title: "Vineyard Lanes", caption: "Bunting over a village street.", ...single("world-village.webp", 1280, 720) },
];

/** Charts from the apps' snapshot tests, beside their topic on the science page. */
export const chartShots: Record<string, Shot> = {
  load: {
    title: "Fitness and form",
    caption: "Fitness, fatigue and form over the last months, with the dashed forecast the plan points to.",
    width: 1344,
    height: 674,
    light: "/shots/fitness-forecast-light.png",
    dark: "/shots/fitness-forecast-dark.png",
  },
  ftp: {
    title: "eFTP and its prediction",
    caption: "eFTP stepping up over the season, and the range it should reach if you ride the plan.",
    width: 1344,
    height: 630,
    light: "/shots/ftp-prediction-light.png",
    dark: "/shots/ftp-prediction-dark.png",
  },
};
