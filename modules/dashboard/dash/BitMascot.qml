import qs.services

Mascot {
    tool: Bit.tool
    mood: Bit.mood
    dancing: Bit.dancing
    danceSpeed: Bit.musicVibe === "calm" ? 1.8 : Bit.musicVibe === "hype" ? 0.6 : 1
    tired: Bit.tired || Bit.night
    worried: Bit.worried
    body: Bit.body
    eye: Bit.eye
    accent: Bit.accent
    outfit: Bit.outfit
}
