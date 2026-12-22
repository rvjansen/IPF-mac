namespace CrxView;

// The horizontal viewport rests in the middle, with room to pan either way.
internal sealed class PageSwipe
{
    private bool armed;

    private long lastWheel;
    private int wheelDistance;
    private bool wheelTurned;

    internal void Reset()
    {
        armed = false;
        wheelDistance = 0;
        wheelTurned = false;
    }

    // Some mouse drivers send a burst of wheel messages, including momentum.
    internal int Wheel(int delta, long milliseconds)
    {
        if (milliseconds - lastWheel > 200)
        {
            wheelDistance = 0;
            wheelTurned = false;
        }
        lastWheel = milliseconds;
        if (!armed || wheelTurned) return 0;
        wheelDistance += delta;
        if (Math.Abs(wheelDistance) < 120) return 0;
        wheelTurned = true;
        return Math.Sign(wheelDistance);
    }

    internal int Finish(double displacement, bool canTurn)
    {
        if (Math.Abs(displacement) < 1)
        {
            armed = true;
            return 0;
        }
        bool turn = armed && canTurn && Math.Abs(displacement) >= 55;
        armed = false;
        return turn ? Math.Sign(displacement) : 0;
    }
}
