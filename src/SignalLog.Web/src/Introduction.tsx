/** What SignalLog is, for a visitor who is not an engineer. It names no numbers, because a setting can change them. */
export function Introduction() {
  return (
    <div className="introduction">
      <p>
        SignalLog is a working system that collects prices of oil and gas futures and shows them on this page within
        seconds. Press &quot;Start live demo&quot;, and the system wakes up in the Microsoft Azure cloud and begins to
        send new prices. It is a portfolio project of Alexey Gane, a software engineer.
      </p>
      <p>
        Real exchange prices are licensed, so the demo shows synthetic prices from a generator that is based on public
        market information. No confidential or licensed data is disclosed.
      </p>
    </div>
  );
}
