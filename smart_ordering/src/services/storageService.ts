import { ref, uploadBytes, getDownloadURL } from 'firebase/storage';
import { storage, DEFAULT_BUSINESS_ID } from '@/config/firebase';

const ALLOWED_MIME_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
const MAX_FILE_SIZE = 5 * 1024 * 1024; // 5MB

export const storageService = {
  /**
   * Upload image to Firebase Storage
   * Path: businesses/{businessId}/{folder}/{timestamp}_{filename}
   */
  async uploadImage(
    file: File,
    folder = 'products',
    businessId = DEFAULT_BUSINESS_ID
  ): Promise<string> {
    if (!file) throw new Error('No file provided for upload.');

    // Validate MIME type
    if (!ALLOWED_MIME_TYPES.includes(file.type)) {
      throw new Error('Invalid image format. Allowed formats: JPG, PNG, WEBP.');
    }

    // Validate size limit (<= 5MB)
    if (file.size > MAX_FILE_SIZE) {
      throw new Error('Image size exceeds maximum allowed limit of 5MB.');
    }

    const cleanName = file.name.replace(/[^a-zA-Z0-9._-]/g, '_');
    const storagePath = `businesses/${businessId}/${folder}/${Date.now()}_${cleanName}`;
    const storageRef = ref(storage, storagePath);

    const snapshot = await uploadBytes(storageRef, file, {
      contentType: file.type,
    });

    const downloadUrl = await getDownloadURL(snapshot.ref);
    return downloadUrl;
  },
};

export default storageService;
