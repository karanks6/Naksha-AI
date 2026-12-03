export type SiteCategory = 'temple' | 'fort' | 'monument' | 'museum' | 'park';

export type SubmissionStatus =
  | 'draft'
  | 'pending'
  | 'changes_requested'
  | 'approved'
  | 'rejected';

export interface LocalizedTextMap {
  en: string;
  [lang: string]: string;
}

export interface SitePhoto {
  url: string;
  attribution: string;
  order: number;
}

export interface PoiSegment {
  id: string;
  order: number;
  text: LocalizedTextMap;
}

export interface SubmissionPoi {
  id: string;
  order: number;
  name: LocalizedTextMap;
  lat: number;
  lng: number;
  triggerRadiusM: number;
  shortFact: LocalizedTextMap;
  segments: PoiSegment[];
  images?: { file: string; attribution: string }[];
}

export interface SubmissionQa {
  id: string;
  question: LocalizedTextMap;
  answer: LocalizedTextMap;
}

export interface EntryFeeInr {
  indian: number;
  foreigner: number;
}

export interface PlaceSubmission {
  id?: string;
  submittedBy: string;
  submitterName: string;
  organization?: string;
  slug: string;
  status: SubmissionStatus;
  name: LocalizedTextMap;
  summary: LocalizedTextMap;
  city: string;
  state: string;
  lat: number;
  lng: number;
  radiusM: number;
  type: SiteCategory;
  unesco: boolean;
  timings: string;
  entryFeeInr: EntryFeeInr;
  thumbnail: string;
  imageAttribution: string;
  photos: SitePhoto[];
  pois: SubmissionPoi[];
  qa: SubmissionQa[];
  reviewNote?: string;
  reviewedBy?: string;
  reviewedAt?: unknown;
  publishedAt?: unknown;
  version: number;
  qrPayload?: string;
  createdAt?: unknown;
  updatedAt?: unknown;
}

export interface UserProfile {
  uid: string;
  email: string;
  displayName: string;
  organization?: string;
  role: 'user' | 'admin';
}

export interface AuditLogEntry {
  id: string;
  submissionId: string;
  slug: string;
  action: 'approved' | 'changes_requested' | 'rejected' | 'edited';
  note?: string;
  actorUid: string;
  actorName?: string;
  createdAt?: unknown;
}
