import { QueryApiError } from './queryApi';

/** A read of the Query API: still running, done with its value, or failed with a message for the page. */
export type Load<T> =
  | { readonly status: 'loading' }
  | { readonly status: 'loaded'; readonly value: T }
  | { readonly status: 'failed'; readonly message: string };

/**
 * Data that the page reads again and again: the last value read, or null before the first one, and the message of the
 * newest read when it failed, or null. A failed read keeps the value of an earlier one. Both null: the first read is
 * under way.
 */
export interface Reading<T> {
  readonly value: T | null;
  readonly failure: string | null;
}

/** A read that has not finished yet. */
export const loading: Load<never> = { status: 'loading' };

/** The message that the page shows for a failed read. */
export function describeFailure(error: unknown): string {
  return error instanceof QueryApiError ? error.message : 'The Query API could not be reached.';
}
