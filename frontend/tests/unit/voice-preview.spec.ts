import { test, expect } from '@playwright/test';
import { voiceClock, voicePreview } from '../../src/lib/voice-preview';

// Same cases as Apple ChatFilesLogicTests.testVoicePreviewShowsTheTranscriptElseTheLength and the
// core's notifications::tests (docs/specs/voice-transcription.md "Previews").
test.describe('voice message previews', () => {
  test('the length as m:ss', () => {
    expect(voiceClock(7.4)).toBe('0:07');
    expect(voiceClock(72.6)).toBe('1:13');
    expect(voiceClock()).toBe('0:00');
  });
  test('the transcript with a mic and the length, else "Voice message"', () => {
    expect(voicePreview(7.4)).toBe('Voice message · 0:07');
    expect(voicePreview(7.4, '  \n ')).toBe('Voice message · 0:07');
    expect(voicePreview(72.6, ' Hey, are we\n still meeting? ')).toBe('🎤 1:13 · Hey, are we still meeting?');
  });
});
