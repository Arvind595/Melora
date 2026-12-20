import { getSettings } from './settings'

let audio: AudioContext | undefined

export function prepareSound(): void {
  if (!getSettings().soundEffects || typeof AudioContext === 'undefined') return
  try {
    audio ??= new AudioContext()
    if (audio.state === 'suspended') void audio.resume().catch(() => undefined)
  } catch {
    // Some devices block audio until a user gesture.
  }
}

export function playSaveSound(): void {
  if (!getSettings().soundEffects || audio?.state !== 'running') return
  const context = audio
  for (const [index, frequency] of [523.25, 783.99].entries()) {
    const time = context.currentTime + index * 0.055
    const note = context.createOscillator()
    const envelope = context.createGain()
    note.type = 'sine'
    note.frequency.value = frequency
    envelope.gain.setValueAtTime(0.001, time)
    envelope.gain.exponentialRampToValueAtTime(0.055, time + 0.018)
    envelope.gain.exponentialRampToValueAtTime(0.001, time + 0.14)
    note.connect(envelope).connect(context.destination)
    note.start(time)
    note.stop(time + 0.145)
    note.onended = () => { note.disconnect(); envelope.disconnect() }
  }
}
