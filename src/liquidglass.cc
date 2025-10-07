#include <napi.h>
#include <string>

#ifdef __APPLE__
extern "C" int AddGlassEffectView(unsigned char *buffer, bool opaque);
extern "C" int AddGlassEffectSubview(unsigned char *buffer, double x, double y, double width, double height, bool opaque);
extern "C" void ConfigureGlassView(int viewId, double cornerRadius, const char *tintHex);
extern "C" void SetGlassViewIntProperty(int viewId, const char *key, long long value);
extern "C" void SetGlassViewStringProperty(int viewId, const char *key, const char *value);
extern "C" void SetGlassViewFrame(int viewId, double x, double y, double width, double height);
#endif

// Create a class that will be exposed to JavaScript
class LiquidGlassNative : public Napi::ObjectWrap<LiquidGlassNative>
{
public:
  // This static method defines the class for JavaScript
  static Napi::Object Init(Napi::Env env, Napi::Object exports)
  {
    // Define the JavaScript class with method(s)
    Napi::Function func = DefineClass(env, "LiquidGlassNative", {
                                           InstanceMethod("addView", &LiquidGlassNative::AddView),
                                           InstanceMethod("addSubview", &LiquidGlassNative::AddSubview),
                                           InstanceMethod("setFrame", &LiquidGlassNative::SetFrame),
                                           InstanceMethod("setVariant", &LiquidGlassNative::SetVariant),
                                           InstanceMethod("setScrimState", &LiquidGlassNative::SetScrimState),
                                           InstanceMethod("setSubduedState", &LiquidGlassNative::SetSubduedState)});

    // Create a persistent reference to the constructor
    Napi::FunctionReference *constructor = new Napi::FunctionReference();
    *constructor = Napi::Persistent(func);
    env.SetInstanceData(constructor);

    // Set the constructor on the exports object
    exports.Set("LiquidGlassNative", func);
    return exports;
  }

  // Constructor
  LiquidGlassNative(const Napi::CallbackInfo &info)
      : Napi::ObjectWrap<LiquidGlassNative>(info) {}

private:
  struct ViewOptions
  {
    double cornerRadius = 0.0;
    std::string tint;
    bool opaque = false;
  };

  static ViewOptions ParseOptions(Napi::Env env, Napi::Value maybeOptions)
  {
    ViewOptions opts;
    if (!maybeOptions.IsObject())
    {
      return opts;
    }

    auto obj = maybeOptions.As<Napi::Object>();
    if (obj.Has("cornerRadius"))
    {
      auto val = obj.Get("cornerRadius");
      if (val.IsNumber())
      {
        opts.cornerRadius = val.As<Napi::Number>().DoubleValue();
      }
    }
    if (obj.Has("tintColor"))
    {
      auto val = obj.Get("tintColor");
      if (val.IsString())
      {
        opts.tint = val.As<Napi::String>().Utf8Value();
      }
    }
    if (obj.Has("opaque"))
    {
      auto val = obj.Get("opaque");
      if (val.IsBoolean())
      {
        opts.opaque = val.As<Napi::Boolean>().Value();
      }
    }

    return opts;
  }

  static bool ParseFrame(Napi::Env env, Napi::Value value, double &x, double &y, double &width, double &height)
  {
    if (!value.IsObject())
    {
      Napi::TypeError::New(env, "Expected frame to be an object with x, y, width and height properties").ThrowAsJavaScriptException();
      return false;
    }

    auto obj = value.As<Napi::Object>();
    auto extract = [&](const char *key, double &out) -> bool {
      if (!obj.Has(key))
      {
        Napi::TypeError::New(env, std::string("Missing frame property: ") + key).ThrowAsJavaScriptException();
        return false;
      }
      auto v = obj.Get(key);
      if (!v.IsNumber())
      {
        Napi::TypeError::New(env, std::string("Frame property '") + key + "' must be a number").ThrowAsJavaScriptException();
        return false;
      }
      out = v.As<Napi::Number>().DoubleValue();
      return true;
    };

    return extract("x", x) && extract("y", y) && extract("width", width) && extract("height", height);
  }

  // New AddView method
  Napi::Value AddView(const Napi::CallbackInfo &info)
  {
    Napi::Env env = info.Env();

    if (info.Length() < 1 || !info[0].IsBuffer())
    {
      Napi::TypeError::New(env, "Expected first argument to be a Buffer returned by getNativeWindowHandle()").ThrowAsJavaScriptException();
      return env.Null();
    }

    auto buffer = info[0].As<Napi::Buffer<unsigned char>>();

    ViewOptions options = ParseOptions(env, info.Length() >= 2 ? info[1] : env.Undefined());

#ifdef __APPLE__
    int viewId = AddGlassEffectView(buffer.Data(), options.opaque);
    if (viewId >= 0)
    {
      ConfigureGlassView(viewId, options.cornerRadius, options.tint.c_str());
    }
    return Napi::Number::New(env, viewId);
#else
    // Not supported on this platform yet
    return Napi::Number::New(env, -1);
#endif
  }

  Napi::Value AddSubview(const Napi::CallbackInfo &info)
  {
    Napi::Env env = info.Env();

    if (info.Length() < 2 || !info[0].IsBuffer())
    {
      Napi::TypeError::New(env, "Expected arguments (handle:Buffer, frame:object, options?:object)").ThrowAsJavaScriptException();
      return env.Null();
    }

    double x = 0.0, y = 0.0, width = 0.0, height = 0.0;
    if (!ParseFrame(env, info[1], x, y, width, height))
    {
      return env.Null();
    }

    auto buffer = info[0].As<Napi::Buffer<unsigned char>>();
    ViewOptions options = ParseOptions(env, info.Length() >= 3 ? info[2] : env.Undefined());

#ifdef __APPLE__
    int viewId = AddGlassEffectSubview(buffer.Data(), x, y, width, height, options.opaque);
    if (viewId >= 0)
    {
      ConfigureGlassView(viewId, options.cornerRadius, options.tint.c_str());
    }
    return Napi::Number::New(env, viewId);
#else
    return Napi::Number::New(env, -1);
#endif
  }

  Napi::Value SetFrame(const Napi::CallbackInfo &info)
  {
    Napi::Env env = info.Env();

    if (info.Length() < 2 || !info[0].IsNumber())
    {
      Napi::TypeError::New(env, "Expected arguments (id:number, frame:object)").ThrowAsJavaScriptException();
      return env.Null();
    }

    double x = 0.0, y = 0.0, width = 0.0, height = 0.0;
    if (!ParseFrame(env, info[1], x, y, width, height))
    {
      return env.Null();
    }

    int id = info[0].As<Napi::Number>().Int32Value();

#ifdef __APPLE__
    SetGlassViewFrame(id, x, y, width, height);
#endif
    return env.Undefined();
  }

  Napi::Value SetVariant(const Napi::CallbackInfo &info)
  {
    Napi::Env env = info.Env();
    if (info.Length() < 2 || !info[0].IsNumber() || !info[1].IsNumber())
    {
      Napi::TypeError::New(env, "Expected (id:number, variant:number)").ThrowAsJavaScriptException();
      return env.Null();
    }
    int id = info[0].As<Napi::Number>().Int32Value();
    long long variant = info[1].As<Napi::Number>().Int64Value();
    ApplyIntProp(id, "variant", variant);
    return env.Undefined();
  }

  Napi::Value SetScrimState(const Napi::CallbackInfo &info)
  {
    Napi::Env env = info.Env();
    if (info.Length() < 2 || !info[0].IsNumber() || !info[1].IsNumber())
    {
      Napi::TypeError::New(env, "Expected (id:number, scrim:number)").ThrowAsJavaScriptException();
      return env.Null();
    }
    int id = info[0].As<Napi::Number>().Int32Value();
    long long scrim = info[1].As<Napi::Number>().Int64Value();
    ApplyIntProp(id, "scrimState", scrim);
    return env.Undefined();
  }

  Napi::Value SetSubduedState(const Napi::CallbackInfo &info)
  {
    Napi::Env env = info.Env();
    if (info.Length() < 2 || !info[0].IsNumber() || !info[1].IsNumber())
    {
      Napi::TypeError::New(env, "Expected (id:number, subdued:number)").ThrowAsJavaScriptException();
      return env.Null();
    }
    int id = info[0].As<Napi::Number>().Int32Value();
    long long subd = info[1].As<Napi::Number>().Int64Value();
    ApplyIntProp(id, "subduedState", subd);
    return env.Undefined();
  }

  static void ApplyIntProp(int id, const char *key, long long v)
  {
#ifdef __APPLE__
    SetGlassViewIntProperty(id, key, v);
#endif
  }
};

// Initialize the addon
Napi::Object Init(Napi::Env env, Napi::Object exports)
{
  return LiquidGlassNative::Init(env, exports);
}

// Register the initialization function
NODE_API_MODULE(liquidglass, Init)
