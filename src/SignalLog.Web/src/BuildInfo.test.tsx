import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { BuildInfo } from './BuildInfo';

afterEach(cleanup);

describe('BuildInfo', () => {
  it('shows the short commit and links it to the repository', () => {
    const commit = 'a97c8653aad00d7626acfabd2d651b996fa3cbe6';

    render(<BuildInfo commit={commit} />);

    const link = screen.getByRole('link');
    expect(link.textContent).toBe('a97c865');
    expect(link.getAttribute('href')).toBe(`https://github.com/AlexeyGane/signallog/commit/${commit}`);
  });

  it('shows dev for a build on a developer machine', () => {
    render(<BuildInfo commit="dev" />);

    expect(screen.getByText('Build dev')).toBeDefined();
    expect(screen.queryByRole('link')).toBeNull();
  });
});
