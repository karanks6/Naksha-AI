/**
 * Resizes and compresses a user-selected image File on an offscreen HTMLCanvasElement
 * into a crisp JPEG data URI under maxChars (~120 KB), matching Firestore rules
 * (`<= 180,000` chars) so photos upload seamlessly without Blaze Storage billing.
 */
export async function compressImageFileToDataUrl(
  file: File,
  maxDimension = 820,
  maxChars = 125000
): Promise<string> {
  if (!file.type.startsWith('image/')) {
    throw new Error('Please choose a valid PNG, JPEG, or WebP image file.');
  }

  const bitmapUrl = URL.createObjectURL(file);
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image();
      el.onload = () => resolve(el);
      el.onerror = () => reject(new Error('Failed to decode image file.'));
      el.src = bitmapUrl;
    });

    let { width, height } = img;
    if (width > maxDimension || height > maxDimension) {
      const ratio = Math.min(maxDimension / width, maxDimension / height);
      width = Math.max(1, Math.round(width * ratio));
      height = Math.max(1, Math.round(height * ratio));
    }

    const canvas = document.createElement('canvas');
    const ctx = canvas.getContext('2d');
    if (!ctx) {
      throw new Error('Canvas 2D context unavailable.');
    }

    let currentWidth = width;
    let currentHeight = height;

    for (let scaleAttempt = 0; scaleAttempt < 3; scaleAttempt++) {
      canvas.width = currentWidth;
      canvas.height = currentHeight;
      ctx.clearRect(0, 0, currentWidth, currentHeight);
      ctx.drawImage(img, 0, 0, currentWidth, currentHeight);

      for (const quality of [0.82, 0.72, 0.62, 0.52]) {
        const encoded = canvas.toDataURL('image/jpeg', quality);
        if (encoded.length <= maxChars) {
          return encoded;
        }
      }

      currentWidth = Math.max(320, Math.round(currentWidth * 0.75));
      currentHeight = Math.max(240, Math.round(currentHeight * 0.75));
    }

    const fallback = canvas.toDataURL('image/jpeg', 0.45);
    if (fallback.length > 175000) {
      throw new Error('Image is still too large after compression. Try a smaller photo.');
    }
    return fallback;
  } finally {
    URL.revokeObjectURL(bitmapUrl);
  }
}
