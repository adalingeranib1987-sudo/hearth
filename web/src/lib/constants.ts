export const CURRENT_GUIDELINES_VERSION = "1.0.0";

export interface LanguageOption {
  code: string;
  label: string;
  native: string;
}

export const SUPPORTED_LANGUAGES: LanguageOption[] = [
  { code: "en", label: "English", native: "English" },
  { code: "hi", label: "Hindi", native: "हिन्दी" },
  { code: "es", label: "Spanish", native: "Español" },
  { code: "fr", label: "French", native: "Français" },
  { code: "de", label: "German", native: "Deutsch" },
  { code: "ja", label: "Japanese", native: "日本語" },
  { code: "pt", label: "Portuguese", native: "Português" },
  { code: "ta", label: "Tamil", native: "தமிழ்" },
  { code: "bn", label: "Bengali", native: "বাংলা" },
  { code: "mr", label: "Marathi", native: "मराठी" },
  { code: "te", label: "Telugu", native: "తెలుగు" },
  { code: "ko", label: "Korean", native: "한국어" },
];

export const LANGUAGE_MAP: Record<string, string> = Object.fromEntries(
  SUPPORTED_LANGUAGES.map((l) => [l.code, l.label]),
);

export const REPORT_REASONS = [
  { value: "harassment", label: "Harassment or bullying" },
  { value: "hate_speech", label: "Hate speech or discrimination" },
  { value: "unsolicited_content", label: "Unsolicited or inappropriate content" },
  { value: "spam", label: "Spam, scams, or promotion" },
  { value: "impersonation", label: "Impersonation" },
  { value: "privacy_violation", label: "Sharing private information (doxxing)" },
  { value: "safety_concern", label: "Immediate safety concern" },
  { value: "other", label: "Other guideline violation" },
] as const;

export const CANONICAL_PLATFORM_GUIDELINES = {
  version: "1.0.0",
  title: "Hearth Platform Community Guidelines",
  publishedAt: "2026-12-22",
  sections: [
    {
      heading: "1. Respect & Mutual Dignity",
      body: "Treat every participant with patience and goodwill. Disagreement around ideas, books, craft, or hobbies is welcome; personal attacks, harassment, demeaning language, or hostility are never tolerated.",
    },
    {
      heading: "2. Consent First — No Unsolicited Contact",
      body: "Hearth is built on deliberate, consent-based connections. Never pressure someone to share personal contact details, turn on their camera, accept an invitation, or move off-platform.",
    },
    {
      heading: "3. Protect Privacy & Keep Rooms Safe",
      body: "Do not record, screenshot, stream, or redistribute video rooms or member discussions without explicit consent from every participant. Never share someone else's personal information.",
    },
    {
      heading: "4. Zero Tolerance for Abuse & Exploitation",
      body: "Hate speech, threats, sexual coercion, self-harm encouragement, illegal content, and coordinated harassment result in immediate suspension and permanent removal from Hearth.",
    },
    {
      heading: "5. Stay On-Topic & Honor Host Moderation",
      body: "Each community sets its own conversational cadence and focus. Listen when a host or moderator asks to mute, pause, or redirect a discussion. Repeat disruptions lead to room removal or community bans.",
    },
    {
      heading: "6. Report Early, Block Freely",
      body: "Blocking is silent, immediate, and bidirectional — blocked members cannot message or invite you. Use the report action whenever you witness behavior that breaks these guidelines. Every report enters an audited human moderation queue.",
    },
  ],
};

export const COVER_IMAGES = [
  "/images/salon.jpg",
  "/images/books.jpg",
  "/images/trails.jpg",
] as const;

export const ROLE_LABELS: Record<string, string> = {
  user: "Member",
  platform_moderator: "Platform Moderator",
  platform_admin: "Platform Admin",
  owner: "Owner",
  moderator: "Moderator",
  member: "Member",
  host: "Host",
  speaker: "Speaker",
  listener: "Listener",
};
