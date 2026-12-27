import { documentationUrl, priceGeneratorUrl, repositoryUrl } from './links';

/** How SignalLog works, for an engineer, with the ways to the documentation and the source code. */
export function EngineerNotes() {
  return (
    <section className="engineer-notes" aria-labelledby="engineer-notes-title">
      <h2 id="engineer-notes-title">How it works</h2>
      <p>
        A price generator sends prices through Azure API Management to an Azure Function, which puts them on a Service
        Bus topic. A second function stores them in Cosmos DB, and this page reads them through a public Query API. The
        code is .NET 10 and React with TypeScript, the infrastructure is described in Bicep, and GitHub Actions deploys
        both. The demo stops by itself when nobody watches it, which keeps the cost low.
      </p>
      <p>
        Exchange data is licensed, so the prices are synthetic: the contract rules and price steps come from public
        exchange specifications, and the other parameters are <a href={priceGeneratorUrl}>documented assumptions</a>.
      </p>
      <p>
        Read the <a href={documentationUrl}>documentation</a> or the <a href={repositoryUrl}>source code on GitHub</a>.
      </p>
    </section>
  );
}
