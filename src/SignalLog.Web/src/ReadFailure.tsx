/** The props of the message of a failed read. */
export interface ReadFailureProps {
  readonly message: string;

  /** Makes the read again, or null while the page does so by itself. */
  readonly onRetry: (() => void) | null;
}

/** The message of a failed read, with a button to try again when nothing else reads the data again. */
export function ReadFailure({ message, onRetry }: ReadFailureProps) {
  return (
    <div className="failure">
      <p role="alert">{message}</p>
      {onRetry && (
        <button type="button" onClick={onRetry}>
          Try again
        </button>
      )}
    </div>
  );
}
