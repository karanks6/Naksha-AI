import { PlaceSubmission, SubmissionPoi, SubmissionQa } from '../types';

export interface GeminiDraftResult {
  summaryEn: string;
  nameHi: string;
  nameTa: string;
  summaryHi: string;
  summaryTa: string;
  pois: SubmissionPoi[];
  qa: SubmissionQa[];
}

export const ADMIN_GEMINI_STORAGE_KEY = 'naksha_register_admin_gemini_key';

export async function generateHeritageDraftWithGemini(
  apiKey: string,
  submission: PlaceSubmission
): Promise<GeminiDraftResult> {
  const key = apiKey.trim();
  if (!key) {
    throw new Error('Enter a Gemini API key first.');
  }

  const prompt = `
You are an expert Indian heritage curator and multilingual audio tour writer for Naksha AI.
Generate verified, respectful, accurate content strictly from the details below. If exact historical dates or builders are uncertain, describe architectural features instead of inventing facts.

Place Name: ${submission.name.en}
City / State: ${submission.city}, ${submission.state}
Category: ${submission.type}
Coordinates: ${submission.lat}, ${submission.lng}
User Notes / Draft Description:
${submission.summary.en}

Return STRICT JSON matching this schema:
{
  "summaryEn": "2-3 clear sentences introducing the place for audio visitors.",
  "nameHi": "Natural Hindi name",
  "nameTa": "Natural Tamil name",
  "summaryHi": "Concise 2 sentence Hindi overview",
  "summaryTa": "Concise 2 sentence Tamil overview",
  "pois": [
    {
      "id": "stop-1",
      "order": 1,
      "titleEn": "Entrance or Main Shrine",
      "shortFactEn": "One sentence highlight (under 20 words).",
      "segmentEn": "25-35 word natural spoken audio tour script.",
      "segmentHi": "Concise Hindi audio translation of this segment.",
      "segmentTa": "Concise Tamil audio translation of this segment."
    }
  ],
  "qa": [
    {
      "questionEn": "When is the best time to visit or what should visitors notice?",
      "answerEn": "Helpful factual 2-sentence answer."
    }
  ]
}
Provide 3 ordered POIs placed near (${submission.lat}, ${submission.lng}) and 3 visitor Q&As.
`.trim();

  const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${encodeURIComponent(key)}`;

  const res = await fetch(endpoint, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      contents: [{ role: 'user', parts: [{ text: prompt }] }],
      generationConfig: {
        responseMimeType: 'application/json',
        temperature: 0.35,
      },
    }),
  });

  if (!res.ok) {
    const errText = await res.text();
    throw new Error(`Gemini request failed (${res.status}): ${errText.slice(0, 180)}`);
  }

  const payload = await res.json();
  const rawText = payload?.candidates?.[0]?.content?.parts?.[0]?.text ?? '';
  if (!rawText) {
    throw new Error('Gemini returned an empty draft.');
  }

  const parsed = JSON.parse(rawText);
  const rawPois = Array.isArray(parsed.pois) ? parsed.pois : [];
  const rawQa = Array.isArray(parsed.qa) ? parsed.qa : [];

  const pois: SubmissionPoi[] = rawPois.slice(0, 6).map((p: Record<string, string>, idx: number) => {
    const offset = (idx - 1) * 0.00018;
    const segId = `s${idx + 1}`;
    return {
      id: `${submission.slug}-stop-${idx + 1}`,
      order: idx + 1,
      name: {
        en: String(p.titleEn || `Stop ${idx + 1}`).slice(0, 120),
      },
      lat: Number((submission.lat + offset).toFixed(6)),
      lng: Number((submission.lng + offset * 0.8).toFixed(6)),
      triggerRadiusM: 25,
      shortFact: {
        en: String(p.shortFactEn || '').slice(0, 240),
      },
      segments: [
        {
          id: segId,
          order: 1,
          text: {
            en: String(p.segmentEn || p.shortFactEn || '').slice(0, 800),
            ...(p.segmentHi ? { hi: String(p.segmentHi).slice(0, 800) } : {}),
            ...(p.segmentTa ? { ta: String(p.segmentTa).slice(0, 800) } : {}),
          },
        },
      ],
    };
  });

  const qa: SubmissionQa[] = rawQa.slice(0, 6).map((item: Record<string, string>, idx: number) => ({
    id: `qa-${idx + 1}`,
    question: { en: String(item.questionEn || '').slice(0, 220) },
    answer: { en: String(item.answerEn || '').slice(0, 800) },
  }));

  return {
    summaryEn: String(parsed.summaryEn || submission.summary.en),
    nameHi: String(parsed.nameHi || ''),
    nameTa: String(parsed.nameTa || ''),
    summaryHi: String(parsed.summaryHi || ''),
    summaryTa: String(parsed.summaryTa || ''),
    pois,
    qa,
  };
}
