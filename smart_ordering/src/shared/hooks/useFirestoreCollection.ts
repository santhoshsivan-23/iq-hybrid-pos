import { useState, useEffect, useRef } from 'react';
import {
  collection,
  query,
  orderBy,
  limit as firestoreLimit,
  onSnapshot,
  QueryConstraint,
  Unsubscribe,
} from 'firebase/firestore';
import { db, DEFAULT_BUSINESS_ID } from '@/config/firebase';

export interface UseFirestoreCollectionOptions {
  businessId?: string;
  orderByField?: string;
  orderDirection?: 'asc' | 'desc';
  limitCount?: number;
  constraints?: QueryConstraint[];
  enabled?: boolean;
}

export interface UseFirestoreCollectionReturn<T> {
  data: T[];
  loading: boolean;
  error: Error | null;
  optimisticUpdate: (id: string, partial: Partial<T>, asyncWrite: () => Promise<void>) => Promise<void>;
  optimisticAdd: (newItem: T, asyncWrite: () => Promise<void>) => Promise<void>;
  optimisticDelete: (id: string, asyncWrite: () => Promise<void>) => Promise<void>;
}

export function useFirestoreCollection<T extends { id: string }>(
  collectionName: string,
  options: UseFirestoreCollectionOptions = {}
): UseFirestoreCollectionReturn<T> {
  const {
    businessId = DEFAULT_BUSINESS_ID,
    orderByField,
    orderDirection = 'asc',
    limitCount,
    constraints = [],
    enabled = true,
  } = options;

  const [data, setData] = useState<T[]>([]);
  const [loading, setLoading] = useState<boolean>(true);
  const [error, setError] = useState<Error | null>(null);

  // Backup snapshot for optimistic rollback
  const backupDataRef = useRef<T[]>([]);

  useEffect(() => {
    if (!enabled) {
      setLoading(false);
      return;
    }

    setLoading(true);
    setError(null);

    const colRef = collection(db, 'businesses', businessId, collectionName);
    const activeConstraints: QueryConstraint[] = [...constraints];

    if (orderByField) {
      activeConstraints.push(orderBy(orderByField, orderDirection));
    }

    if (limitCount) {
      activeConstraints.push(firestoreLimit(limitCount));
    }

    const q = query(colRef, ...activeConstraints);

    const unsubscribe: Unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const items = snapshot.docs.map((docSnap) => ({
          id: docSnap.id,
          ...docSnap.data(),
        })) as T[];

        setData(items);
        backupDataRef.current = items;
        setLoading(false);
      },
      (err) => {
        console.error(`useFirestoreCollection error on ${collectionName}:`, err);
        setError(err);
        setLoading(false);
      }
    );

    return () => {
      unsubscribe();
    };
  }, [collectionName, businessId, orderByField, orderDirection, limitCount, enabled]);

  /**
   * Optimistically update an existing document, rolling back on write error
   */
  const optimisticUpdate = async (
    id: string,
    partial: Partial<T>,
    asyncWrite: () => Promise<void>
  ): Promise<void> => {
    const previous = [...data];
    setData((current) =>
      current.map((item) => (item.id === id ? { ...item, ...partial } : item))
    );

    try {
      await asyncWrite();
    } catch (err: any) {
      console.warn(`Optimistic update failed for ${id}, rolling back:`, err);
      setData(previous);
      throw err;
    }
  };

  /**
   * Optimistically add a new item, rolling back on error
   */
  const optimisticAdd = async (
    newItem: T,
    asyncWrite: () => Promise<void>
  ): Promise<void> => {
    const previous = [...data];
    setData((current) => [newItem, ...current]);

    try {
      await asyncWrite();
    } catch (err: any) {
      console.warn('Optimistic add failed, rolling back:', err);
      setData(previous);
      throw err;
    }
  };

  /**
   * Optimistically remove an item, rolling back on error
   */
  const optimisticDelete = async (
    id: string,
    asyncWrite: () => Promise<void>
  ): Promise<void> => {
    const previous = [...data];
    setData((current) => current.filter((item) => item.id !== id));

    try {
      await asyncWrite();
    } catch (err: any) {
      console.warn(`Optimistic delete failed for ${id}, rolling back:`, err);
      setData(previous);
      throw err;
    }
  };

  return {
    data,
    loading,
    error,
    optimisticUpdate,
    optimisticAdd,
    optimisticDelete,
  };
}

export default useFirestoreCollection;
