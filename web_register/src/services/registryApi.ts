import { User } from 'firebase/auth';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import { db, PORTAL_ORIGIN, PRIMARY_ADMIN_EMAIL } from '../firebase';
import {
  AuditLogEntry,
  PlaceSubmission,
  SubmissionStatus,
  UserProfile,
} from '../types';

export function slugifyTitle(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 88);
}

export function buildQrPayload(slug: string): string {
  return `${PORTAL_ORIGIN}/s/${slug}`;
}

export async function ensureUserProfile(
  user: User,
  overrides?: { displayName?: string; organization?: string }
): Promise<UserProfile> {
  const userRef = doc(db, 'users', user.uid);
  const snap = await getDoc(userRef);

  const safeName = (
    overrides?.displayName ||
    user.displayName ||
    user.email?.split('@')[0] ||
    'Contributor'
  )
    .trim()
    .slice(0, 100);

  const safeOrg = (overrides?.organization ?? '').trim().slice(0, 120);

  if (!snap.exists()) {
    const profile: UserProfile = {
      uid: user.uid,
      email: (user.email ?? 'unknown@naksha.local').slice(0, 160),
      displayName: safeName,
      ...(safeOrg ? { organization: safeOrg } : {}),
      role: 'user',
    };
    await setDoc(userRef, {
      ...profile,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    return profile;
  }

  const data = snap.data() as UserProfile;
  if (overrides?.displayName || overrides?.organization !== undefined) {
    await updateDoc(userRef, {
      displayName: safeName,
      ...(overrides?.organization !== undefined ? { organization: safeOrg } : {}),
      updatedAt: serverTimestamp(),
    });
    return {
      ...data,
      displayName: safeName,
      organization: overrides?.organization ?? data.organization,
    };
  }
  return data;
}

export async function checkIsAdmin(user: User | null): Promise<boolean> {
  if (!user) return false;
  if (
    user.email?.toLowerCase() === PRIMARY_ADMIN_EMAIL.toLowerCase() &&
    user.emailVerified
  ) {
    return true;
  }
  try {
    const tokenResult = await user.getIdTokenResult();
    if (tokenResult.claims.admin === true) return true;
  } catch {
    // Ignore token refresh errors cleanly.
  }
  try {
    const adminSnap = await getDoc(doc(db, 'admins', user.uid));
    return adminSnap.exists();
  } catch {
    return false;
  }
}

export async function checkSlugAvailable(
  slug: string,
  currentSubmissionId?: string
): Promise<{ available: boolean; reason?: string }> {
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(slug) || slug.length < 3) {
    return {
      available: false,
      reason: 'Slug must use lowercase letters, numbers, and hyphens (min 3 chars).',
    };
  }
  const slugDoc = await getDoc(doc(db, 'slug_registry', slug));
  if (!slugDoc.exists()) return { available: true };
  const data = slugDoc.data();
  if (currentSubmissionId && data.submissionId === currentSubmissionId) {
    return { available: true };
  }
  return {
    available: false,
    reason: 'This QR code ID is already claimed by another monument.',
  };
}

function sanitizeSubmissionForWrite(
  submission: PlaceSubmission,
  targetStatus: SubmissionStatus
): Record<string, unknown> {
  const slug = slugifyTitle(submission.slug);
  const cleanedPhotos = (submission.photos ?? [])
    .filter((p) => p.url.trim().length > 0)
    .slice(0, 5)
    .map((p, idx) => ({
      url: p.url.trim(),
      attribution: p.attribution.trim().slice(0, 200),
      order: idx + 1,
    }));

  const primaryThumb =
    submission.thumbnail.trim() || cleanedPhotos[0]?.url || '';

  return {
    submittedBy: submission.submittedBy,
    submitterName: submission.submitterName.trim().slice(0, 100),
    organization: (submission.organization ?? '').trim().slice(0, 120),
    slug,
    status: targetStatus,
    name: submission.name,
    summary: submission.summary,
    city: submission.city.trim().slice(0, 100),
    state: submission.state.trim().slice(0, 100),
    lat: Number(submission.lat),
    lng: Number(submission.lng),
    radiusM: Math.min(5000, Math.max(50, Math.round(Number(submission.radiusM) || 400))),
    type: submission.type,
    unesco: Boolean(submission.unesco),
    timings: submission.timings.trim().slice(0, 160),
    entryFeeInr: {
      indian: Math.max(0, Math.round(Number(submission.entryFeeInr?.indian) || 0)),
      foreigner: Math.max(0, Math.round(Number(submission.entryFeeInr?.foreigner) || 0)),
    },
    thumbnail: primaryThumb,
    imageAttribution: (
      submission.imageAttribution.trim() ||
      cleanedPhotos[0]?.attribution ||
      submission.submitterName
    ).slice(0, 240),
    photos: cleanedPhotos,
    pois: (submission.pois ?? []).slice(0, 40).map((poi, idx) => ({
      ...poi,
      order: idx + 1,
      lat: Number(poi.lat),
      lng: Number(poi.lng),
      triggerRadiusM: Math.min(200, Math.max(10, Math.round(Number(poi.triggerRadiusM) || 25))),
    })),
    qa: (submission.qa ?? []).slice(0, 30),
    qrPayload: buildQrPayload(slug),
  };
}

export async function saveUserSubmission(
  user: User,
  submission: PlaceSubmission,
  targetStatus: 'draft' | 'pending'
): Promise<string> {
  const slug = slugifyTitle(submission.slug || submission.name.en);
  const avail = await checkSlugAvailable(slug, submission.id);
  if (!avail.available) {
    throw new Error(avail.reason || 'QR slug unavailable.');
  }

  const submissionRef = submission.id
    ? doc(db, 'submissions', submission.id)
    : doc(collection(db, 'submissions'));

  const payload = sanitizeSubmissionForWrite(
    {
      ...submission,
      submittedBy: user.uid,
      slug,
    },
    targetStatus
  );

  const batch = writeBatch(db);
  const slugRef = doc(db, 'slug_registry', slug);
  const slugSnap = await getDoc(slugRef);
  if (!slugSnap.exists()) {
    batch.set(slugRef, {
      ownerUid: user.uid,
      submissionId: submissionRef.id,
      createdAt: serverTimestamp(),
    });
  }

  if (!submission.id) {
    batch.set(submissionRef, {
      ...payload,
      version: 1,
      reviewNote: '',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  } else {
    batch.update(submissionRef, {
      ...payload,
      updatedAt: serverTimestamp(),
    });
  }

  await batch.commit();
  return submissionRef.id;
}

export async function deleteUserDraft(
  submissionId: string,
  slug: string
): Promise<void> {
  await deleteDoc(doc(db, 'submissions', submissionId));
  try {
    await deleteDoc(doc(db, 'slug_registry', slug));
  } catch {
    // Ignore if slug belongs to an approved site.
  }
}

export async function fetchUserSubmissions(uid: string): Promise<PlaceSubmission[]> {
  const q = query(
    collection(db, 'submissions'),
    where('submittedBy', '==', uid),
    orderBy('updatedAt', 'desc'),
    limit(100)
  );
  const snap = await getDocs(q);
  return snap.docs.map((d) => ({
    ...(d.data() as PlaceSubmission),
    id: d.id,
  }));
}

export async function fetchSubmissionById(
  id: string
): Promise<PlaceSubmission | null> {
  const snap = await getDoc(doc(db, 'submissions', id));
  if (!snap.exists()) return null;
  return { ...(snap.data() as PlaceSubmission), id: snap.id };
}

export async function fetchAdminSubmissions(
  statusFilter?: SubmissionStatus | 'all'
): Promise<PlaceSubmission[]> {
  const q =
    statusFilter && statusFilter !== 'all'
      ? query(
          collection(db, 'submissions'),
          where('status', '==', statusFilter),
          orderBy('updatedAt', 'desc'),
          limit(100)
        )
      : query(
          collection(db, 'submissions'),
          orderBy('updatedAt', 'desc'),
          limit(120)
        );
  const snap = await getDocs(q);
  return snap.docs.map((d) => ({
    ...(d.data() as PlaceSubmission),
    id: d.id,
  }));
}

export async function adminSaveAndPublishSubmission(
  adminUser: User,
  submission: PlaceSubmission,
  reviewNote: string
): Promise<number> {
  if (!submission.id) {
    throw new Error('Submission ID required to publish.');
  }

  const slug = slugifyTitle(submission.slug);
  const approvedRef = doc(db, 'approved_sites', slug);
  const existingApproved = await getDoc(approvedRef);
  const nextVersion = existingApproved.exists()
    ? (Number(existingApproved.data().version) || 1) + 1
    : Math.max(1, Number(submission.version) || 1);

  const sanitized = sanitizeSubmissionForWrite(submission, 'approved');
  const noteTrimmed = reviewNote.trim().slice(0, 1000);
  const createdAtVal = submission.createdAt ?? serverTimestamp();

  const batch = writeBatch(db);

  batch.update(doc(db, 'submissions', submission.id), {
    ...sanitized,
    version: nextVersion,
    reviewNote: noteTrimmed,
    reviewedBy: adminUser.uid,
    reviewedAt: serverTimestamp(),
    publishedAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });

  batch.set(approvedRef, {
    ...sanitized,
    version: nextVersion,
    reviewNote: noteTrimmed,
    reviewedBy: adminUser.uid,
    reviewedAt: serverTimestamp(),
    publishedAt: serverTimestamp(),
    createdAt: createdAtVal,
    updatedAt: serverTimestamp(),
  });

  const logRef = doc(collection(db, 'audit_logs'));
  batch.set(logRef, {
    submissionId: submission.id,
    slug,
    action: existingApproved.exists() ? 'edited' : 'approved',
    note: noteTrimmed || 'Approved and published live to Naksha AI.',
    actorUid: adminUser.uid,
    actorName: (adminUser.displayName || adminUser.email || 'Admin').slice(0, 80),
    createdAt: serverTimestamp(),
  });

  await batch.commit();
  return nextVersion;
}

export async function adminRejectOrRequestChanges(
  adminUser: User,
  submission: PlaceSubmission,
  decision: 'changes_requested' | 'rejected',
  note: string
): Promise<void> {
  if (!submission.id) throw new Error('Submission ID required.');
  const trimmedNote = note.trim().slice(0, 1000);
  if (!trimmedNote) {
    throw new Error('Please enter a note explaining the reason to the contributor.');
  }

  const sanitized = sanitizeSubmissionForWrite(submission, decision);
  const batch = writeBatch(db);

  batch.update(doc(db, 'submissions', submission.id), {
    ...sanitized,
    reviewNote: trimmedNote,
    reviewedBy: adminUser.uid,
    reviewedAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });

  const logRef = doc(collection(db, 'audit_logs'));
  batch.set(logRef, {
    submissionId: submission.id,
    slug: slugifyTitle(submission.slug),
    action: decision,
    note: trimmedNote,
    actorUid: adminUser.uid,
    actorName: (adminUser.displayName || adminUser.email || 'Admin').slice(0, 80),
    createdAt: serverTimestamp(),
  });

  await batch.commit();
}

export async function adminUnpublishSite(
  adminUser: User,
  submission: PlaceSubmission,
  reason: string
): Promise<void> {
  if (!submission.id) return;
  const slug = slugifyTitle(submission.slug);
  const batch = writeBatch(db);
  batch.delete(doc(db, 'approved_sites', slug));
  batch.update(doc(db, 'submissions', submission.id), {
    status: 'rejected',
    reviewNote: reason.trim().slice(0, 1000) || 'Removed from live directory by admin.',
    reviewedBy: adminUser.uid,
    reviewedAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });
  batch.set(doc(collection(db, 'audit_logs')), {
    submissionId: submission.id,
    slug,
    action: 'rejected',
    note: reason.trim() || 'Unpublished from live directory.',
    actorUid: adminUser.uid,
    actorName: (adminUser.displayName || adminUser.email || 'Admin').slice(0, 80),
    createdAt: serverTimestamp(),
  });
  await batch.commit();
}

export async function fetchApprovedSites(): Promise<PlaceSubmission[]> {
  const q = query(
    collection(db, 'approved_sites'),
    orderBy('publishedAt', 'desc'),
    limit(100)
  );
  const snap = await getDocs(q);
  return snap.docs.map((d) => ({
    ...(d.data() as PlaceSubmission),
    id: d.id,
  }));
}

export async function fetchApprovedSiteBySlug(
  slug: string
): Promise<PlaceSubmission | null> {
  const cleanSlug = slugifyTitle(slug);
  if (!cleanSlug) return null;
  const snap = await getDoc(doc(db, 'approved_sites', cleanSlug));
  if (!snap.exists()) return null;
  return { ...(snap.data() as PlaceSubmission), id: snap.id };
}

export async function fetchAuditLogs(): Promise<AuditLogEntry[]> {
  const q = query(
    collection(db, 'audit_logs'),
    orderBy('createdAt', 'desc'),
    limit(60)
  );
  const snap = await getDocs(q);
  return snap.docs.map((d) => ({
    ...(d.data() as AuditLogEntry),
    id: d.id,
  }));
}
