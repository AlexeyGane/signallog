import { formatAge, formatPrice, type PriceRow } from './prices';
import { SourceBadge } from './SourceBadge';

/** The latest prices: instrument, price type, price, source and age. */
export function PriceTable({ rows, now }: { readonly rows: readonly PriceRow[]; readonly now: Date }) {
  return (
    <table className="prices">
      <thead>
        <tr>
          <th scope="col">Instrument</th>
          <th scope="col">Type</th>
          <th scope="col">Price</th>
          <th scope="col">Source</th>
          <th scope="col">Age</th>
        </tr>
      </thead>
      <tbody>
        {rows.map(({ id, tick }) => (
          <tr key={id}>
            <td>{tick.instrumentId}</td>
            <td>{tick.priceType}</td>
            <td className="number">{formatPrice(tick)}</td>
            <td>
              <SourceBadge kind={tick.sourceKind} />
            </td>
            <td className="number">
              <time dateTime={tick.eventTimeUtc} title={tick.eventTimeUtc}>
                {formatAge(tick.eventTimeUtc, now)}
              </time>
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
