import { maxBarInstruments } from './contracts/query-parameters-v1';
import { formatChange } from './lines';
import { toChangeSinceStart, type PriceMove, type PriceMoves } from './priceMoves';
import { formatAge, formatPrice, type PriceRow } from './prices';
import { SourceBadge } from './SourceBadge';
import { formatUtcTime } from './utcTime';

/** The props of the price table. */
export interface PriceTableProps {
  readonly rows: readonly PriceRow[];
  readonly now: Date;
  /** How the prices have moved since the demo started, or null before the first demo. */
  readonly moves: PriceMoves | null;
  /** The instruments on the open chart; none without a chart. */
  readonly chartInstrumentIds: readonly string[];
  /** Opens the chart of the instrument alone. */
  readonly onSelect: (instrumentId: string) => void;
  /** Adds the instrument to the chart, or takes it off. */
  readonly onToggle: (instrumentId: string) => void;
}

/**
 * The latest prices: instrument, price type, price, change since the start of the demo, source and age. A click on an
 * instrument opens its chart; the checkbox of an instrument adds it to the chart, which compares two or more.
 */
export function PriceTable({ rows, now, moves, chartInstrumentIds, onSelect, onToggle }: PriceTableProps) {
  return (
    <div className="prices-scroll">
      <table className="prices">
        <thead>
          <tr>
            <th scope="col">Compare</th>
            <th scope="col">Instrument</th>
            <th scope="col">Type</th>
            <th scope="col">Price</th>
            <th scope="col">Change</th>
            <th scope="col">Source</th>
            <th scope="col">Age</th>
          </tr>
        </thead>
        <tbody>
          {rows.map(({ key, price, expired }) => {
            const selected = chartInstrumentIds.includes(price.instrumentId);
            return (
              <tr
                key={key}
                className={selected ? 'selected' : undefined}
                onClick={() => {
                  onSelect(price.instrumentId);
                }}
              >
                {/* The click on the checkbox is not a click on the row. Bars are made of last trades, so only they have one */}
                <td
                  onClick={(event) => {
                    event.stopPropagation();
                  }}
                >
                  {price.priceType === 'LAST' && (
                    <input
                      type="checkbox"
                      aria-label={`Compare ${price.instrumentId}`}
                      checked={selected}
                      disabled={!selected && chartInstrumentIds.length >= maxBarInstruments}
                      onChange={() => {
                        onToggle(price.instrumentId);
                      }}
                    />
                  )}
                </td>
                <td>
                  {/* The button makes the row reachable by keyboard; the click on the row is for the mouse */}
                  <button type="button" className="instrument" aria-pressed={selected}>
                    {price.instrumentId}
                  </button>
                  {expired && <span className="expired"> expired</span>}
                </td>
                <td>{price.priceType}</td>
                <td className="number">
                  <Direction move={moves?.[key]} /> {formatPrice(price)}
                </td>
                <td className="number">
                  <Change move={moves?.[key]} />
                </td>
                <td>
                  <SourceBadge kind={price.sourceKind} />
                </td>
                <td className="number">
                  <time dateTime={price.eventTimeUtc} title={price.eventTimeUtc}>
                    {formatAge(price.eventTimeUtc, now)}
                  </time>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}

/**
 * The arrow from the previous price on the page to this one. Before the price has changed in this demo its place is
 * empty and as wide as the arrow: a dash there reads as a minus sign.
 */
function Direction({ move }: { readonly move: PriceMove | undefined }) {
  switch (move?.direction) {
    case 'up':
      return (
        <span className="direction up" role="img" aria-label="up">
          ▲
        </span>
      );
    case 'down':
      return (
        <span className="direction down" role="img" aria-label="down">
          ▼
        </span>
      );
    default:
      return <span className="direction" />;
  }
}

const noChange = '–';

/** The change in percent since the first new price of the demo on this page; a dash before there is one. */
function Change({ move }: { readonly move: PriceMove | undefined }) {
  const change = toChangeSinceStart(move);
  if (change === null || !move?.base) return noChange;
  return <span title={`since ${formatUtcTime(new Date(move.base.eventTimeUtc))} UTC`}>{formatChange(change)}</span>;
}
