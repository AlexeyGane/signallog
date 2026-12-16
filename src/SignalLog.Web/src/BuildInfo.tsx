const repository = 'https://github.com/AlexeyGane/signallog';
const shortCommitLength = 7;

/** The commit that the page was built from, linked to the repository; a build on a developer machine shows dev. */
export function BuildInfo({ commit }: { commit: string }) {
  if (commit === 'dev') {
    return <footer className="build">Build dev</footer>;
  }

  return (
    <footer className="build">
      Build{' '}
      <a href={`${repository}/commit/${commit}`}>
        <code>{commit.slice(0, shortCommitLength)}</code>
      </a>
    </footer>
  );
}
