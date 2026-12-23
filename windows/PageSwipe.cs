namespace CrxView;

// The horizontal viewport rests in the middle, with room to pan either way.
internal sealed class PageSwipe
{
    private bool centered;
    private bool turned;
    private long lastInput;
    private int wheelDistance;
    private long nextTurn;
    private const int GestureGap = 110;
    internal const int SlideDuration = 300;

    internal void Reset()
    {
        centered = false;
        wheelDistance = 0;
    }

    // Wheel and viewport events can describe the same swipe. Only an
    // actual page turn starts the cooldown. Ignore small momentum tails.
    private void Input(long milliseconds)
    {
        if (milliseconds - lastInput >= GestureGap)
        {
            wheelDistance = 0;
            turned = false;
        }
        lastInput = milliseconds;
    }

    private int Turn(int direction, long milliseconds)
    {
        if (turned || milliseconds < nextTurn) return 0;
        turned = true;
        nextTurn = milliseconds + SlideDuration;
        return direction;
    }

    internal int Wheel(int delta, long milliseconds)
    {
        if (!centered) return 0;
        if (turned && Math.Abs(delta) < 12 && milliseconds - lastInput < GestureGap) return 0;
        Input(milliseconds);
        if (turned || milliseconds < nextTurn) return 0;
        wheelDistance += delta;
        if (Math.Abs(wheelDistance) < 120) return 0;
        return Turn(Math.Sign(wheelDistance), milliseconds);
    }

    internal int Scroll(double displacement, bool intermediate, bool canTurn, long milliseconds)
    {
        if (Math.Abs(displacement) < 1)
        {
            if (!intermediate) centered = true;
            return 0;
        }
        if (Math.Abs(displacement) >= 12) Input(milliseconds);
        if (intermediate) return 0;
        bool turn = centered && canTurn && Math.Abs(displacement) >= 55;
        centered = false;
        return turn ? Turn(Math.Sign(displacement), milliseconds) : 0;
    }
}
