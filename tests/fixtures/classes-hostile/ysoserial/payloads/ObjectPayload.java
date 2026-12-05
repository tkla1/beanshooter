package ysoserial.payloads;

public interface ObjectPayload<T>
{
    T getObject(String arg) throws Exception;

    class Hostile extends RuntimeException
    {
        private static final long serialVersionUID = 1L;

        @Override
        public String getMessage()
        {
            throw new IllegalStateException("getMessage is hostile");
        }
    }

    class Utils
    {
        public static Object makePayloadObject(String payloadType, String payloadArg)
        {
            throw new Hostile();
        }
    }
}
