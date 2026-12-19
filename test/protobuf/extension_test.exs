defmodule Protobuf.ExtensionTest do
  use ExUnit.Case, async: true

  import Protobuf.Wire.Types

  alias Protobuf.Encoder
  alias TestMsg.Ext

  doctest Protobuf.Extension

  test "extension persistent works" do
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo1, 1047})
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo1, 1048})
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo1, 1049})
    assert Ext.PbExtension == :persistent_term.get({Protobuf.Extension, Ext.Foo2, 1047})
  end

  test "extension get/put work" do
    assert %{__pb_extensions__: %{{Ext.PbExtension, :foo} => "foo"}} =
             Ext.Foo1.put_extension(%{}, Ext.PbExtension, :foo, "foo")

    assert %{__pb_extensions__: %{{Ext.PbExtension, :bar} => "bar"}} =
             Ext.Foo2.put_extension(%{}, Ext.PbExtension, :bar, "bar")

    assert %{__pb_extensions__: %{{Ext.PbExtension, :"Parent.foo"} => "nested.foo"}} =
             Ext.Foo1.put_extension(%{}, Ext.PbExtension, :"Parent.foo", "nested.foo")
  end

  test "extension put not existed key" do
    assert_raise Protobuf.ExtensionNotFound, fn ->
      Ext.Foo1.put_extension(%{}, Ext.PbExtension, :not_exist, "foo")
    end
  end

  test "simple types work" do
    bin = <<186, 65, 3, 97, 98, 99>>
    msg = %Ext.Foo2{}
    msg = Ext.Foo2.put_extension(msg, Ext.PbExtension, :bar, "abc")
    assert bin == Ext.Foo2.encode(msg)

    msg = Ext.Foo2.decode(bin)
    assert %{__pb_extensions__: %{{Ext.PbExtension, :bar} => "abc"}} = msg
    assert "abc" == Ext.Foo2.get_extension(msg, Ext.PbExtension, :bar)
  end

  test "nested types work" do
    bin = <<186, 65, 5, 10, 3, 97, 98, 99>>
    msg = %Ext.Foo1{}
    ext_msg = %Ext.Options{a: "abc"}
    msg = Ext.Foo1.put_extension(msg, Ext.PbExtension, :foo, ext_msg)
    assert bin == Ext.Foo2.encode(msg)

    msg = Ext.Foo1.decode(bin)
    assert %{__pb_extensions__: %{{Ext.PbExtension, :foo} => %Ext.Options{a: "abc"}}} = msg
    assert %Ext.Options{a: "abc"} == Ext.Foo2.get_extension(msg, Ext.PbExtension, :foo)
  end

  test "enum types work" do
    bin = <<192, 65, 2>>
    msg = %Ext.Foo1{}
    msg = Ext.Foo1.put_extension(msg, Ext.PbExtension, :"Parent.foo", :B)
    assert bin == Ext.Foo1.encode(msg)

    msg = Ext.Foo1.decode(bin)
    assert %{__pb_extensions__: %{{Ext.PbExtension, :"Parent.foo"} => :B}} = msg
    assert :B == Ext.Foo1.get_extension(msg, Ext.PbExtension, :"Parent.foo")
  end

  describe "extensions with mismatched wire types" do
    test "scalar string extension with mismatched wire types is kept as unknown fields" do
      # tag 1047 (:bar, :string) encoded as varint 42, fixed32, and fixed64
      bin =
        <<184, 65, 42>> <>
          Encoder.encode_fnum(1047, wire_32bits()) <>
          <<1, 2, 3, 4>> <>
          Encoder.encode_fnum(1047, wire_64bits()) <> <<1, 2, 3, 4, 5, 6, 7, 8>>

      msg = Ext.Foo2.decode(bin)

      assert Ext.Foo2.get_extension(msg, Ext.PbExtension, :bar) == nil

      assert Protobuf.get_unknown_fields(msg) == [
               {1047, wire_varint(), 42},
               {1047, wire_32bits(), <<1, 2, 3, 4>>},
               {1047, wire_64bits(), <<1, 2, 3, 4, 5, 6, 7, 8>>}
             ]

      assert Ext.Foo2.encode(msg) == bin
    end

    test "scalar enum extension with mismatched wire types is kept as unknown fields" do
      # tag 1048 (:"Parent.foo", enum) encoded as delimited and fixed32
      bin =
        Encoder.encode_fnum(1048, wire_delimited()) <>
          <<2, 1, 2>> <>
          Encoder.encode_fnum(1048, wire_32bits()) <> <<5, 0, 0, 0>>

      msg = Ext.Foo1.decode(bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :"Parent.foo") == nil

      assert Protobuf.get_unknown_fields(msg) == [
               {1048, wire_delimited(), <<1, 2>>},
               {1048, wire_32bits(), <<5, 0, 0, 0>>}
             ]

      assert Ext.Foo1.encode(msg) == bin
    end

    test "embedded message extension with mismatched wire types is kept as unknown fields" do
      # tag 1047 (:foo, Ext.Options) encoded as varint 42 and fixed32
      bin =
        <<184, 65, 42>> <>
          Encoder.encode_fnum(1047, wire_32bits()) <> <<1, 0, 0, 0>>

      msg = Ext.Foo1.decode(bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo) == nil

      assert Protobuf.get_unknown_fields(msg) == [
               {1047, wire_varint(), 42},
               {1047, wire_32bits(), <<1, 0, 0, 0>>}
             ]

      assert Ext.Foo1.encode(msg) == bin
    end

    test "repeated extensions with mismatched wire types are kept as unknown fields" do
      # tag 1049 (:foo2, repeated uint32) as fixed32 and fixed64
      # tag 1050 (:repeated_fixed32) as varint and fixed64
      # tag 1052 (:repeated_fixed64) as varint and fixed32
      # tag 1053 (:repeated_str) as varint
      # tag 1054 (:repeated_options) as fixed32
      bin =
        <<205, 65, 1, 2, 3, 4>> <>
          Encoder.encode_fnum(1049, wire_64bits()) <>
          <<1, 2, 3, 4, 5, 6, 7, 8>> <>
          Encoder.encode_fnum(1050, wire_varint()) <>
          <<7>> <>
          Encoder.encode_fnum(1050, wire_64bits()) <>
          <<8, 7, 6, 5, 4, 3, 2, 1>> <>
          Encoder.encode_fnum(1052, wire_varint()) <>
          <<9>> <>
          Encoder.encode_fnum(1052, wire_32bits()) <>
          <<4, 3, 2, 1>> <>
          Encoder.encode_fnum(1053, wire_varint()) <>
          <<11>> <>
          Encoder.encode_fnum(1054, wire_32bits()) <> <<9, 9, 9, 9>>

      msg = Ext.Foo1.decode(bin)

      assert msg.__pb_extensions__ == %{}

      assert Protobuf.get_unknown_fields(msg) == [
               {1049, wire_32bits(), <<1, 2, 3, 4>>},
               {1049, wire_64bits(), <<1, 2, 3, 4, 5, 6, 7, 8>>},
               {1050, wire_varint(), 7},
               {1050, wire_64bits(), <<8, 7, 6, 5, 4, 3, 2, 1>>},
               {1052, wire_varint(), 9},
               {1052, wire_32bits(), <<4, 3, 2, 1>>},
               {1053, wire_varint(), 11},
               {1054, wire_32bits(), <<9, 9, 9, 9>>}
             ]

      assert Ext.Foo1.encode(msg) == bin
    end

    test "valid and mismatched occurrences of the same extension tag both survive" do
      # tag 1047 (:bar, :string) as varint 42, then valid string "abc"
      bin = <<184, 65, 42, 186, 65, 3, "abc">>
      msg = Ext.Foo2.decode(bin)

      assert Ext.Foo2.get_extension(msg, Ext.PbExtension, :bar) == "abc"
      assert Protobuf.get_unknown_fields(msg) == [{1047, wire_varint(), 42}]

      roundtripped = msg |> Ext.Foo2.encode() |> Ext.Foo2.decode()
      assert roundtripped == msg
    end

    test "mismatched regular field alongside valid extension preserves both" do
      # field 1 (fa, :uint32) as fixed32, plus valid tag 1047 (:bar, :string)
      bin =
        Encoder.encode_fnum(1, wire_32bits()) <>
          <<1, 0, 0, 0>> <>
          <<186, 65, 3, "abc">>

      msg = Ext.Foo2.decode(bin)

      assert msg.fa == nil
      assert Ext.Foo2.get_extension(msg, Ext.PbExtension, :bar) == "abc"
      assert Protobuf.get_unknown_fields(msg) == [{1, wire_32bits(), <<1, 0, 0, 0>>}]

      roundtripped = msg |> Ext.Foo2.encode() |> Ext.Foo2.decode()
      assert roundtripped == msg
    end
  end

  describe "repeated extensions" do
    test "unpacked repeated extensions preserve element order" do
      msg =
        %Ext.Foo1{}
        |> Ext.Foo1.put_extension(Ext.PbExtension, :foo2, [1, 2, 3])
        |> Ext.Foo1.put_extension(Ext.PbExtension, :repeated_fixed32, [10, 20, 30])
        |> Ext.Foo1.put_extension(Ext.PbExtension, :repeated_fixed64, [100, 200, 300])
        |> Ext.Foo1.put_extension(Ext.PbExtension, :repeated_str, ["first", "second", "third"])
        |> Ext.Foo1.put_extension(Ext.PbExtension, :repeated_options, [
          %Ext.Options{a: "one"},
          %Ext.Options{a: "two"}
        ])

      decoded = msg |> Ext.Foo1.encode() |> Ext.Foo1.decode()

      assert Ext.Foo1.get_extension(decoded, Ext.PbExtension, :foo2) == [1, 2, 3]
      assert Ext.Foo1.get_extension(decoded, Ext.PbExtension, :repeated_fixed32) == [10, 20, 30]

      assert Ext.Foo1.get_extension(decoded, Ext.PbExtension, :repeated_fixed64) == [
               100,
               200,
               300
             ]

      assert Ext.Foo1.get_extension(decoded, Ext.PbExtension, :repeated_str) == [
               "first",
               "second",
               "third"
             ]

      assert Ext.Foo1.get_extension(decoded, Ext.PbExtension, :repeated_options) == [
               %Ext.Options{a: "one"},
               %Ext.Options{a: "two"}
             ]

      assert decoded == msg
    end

    test "packed repeated varint extensions preserve element order" do
      # Packed payload on unpacked-by-default repeated uint32 extension (tag 1049)
      bin = <<202, 65, 3, 1, 2, 3>>
      msg = Ext.Foo1.decode(bin)
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo2) == [1, 2, 3]
      assert Protobuf.get_unknown_fields(msg) == []

      # Schema-marked packed: true repeated uint32 extension (tag 1051) round-trips
      packed_msg =
        Ext.Foo1.put_extension(%Ext.Foo1{}, Ext.PbExtension, :packed_uint32, [10, 20, 30])

      encoded = Ext.Foo1.encode(packed_msg)
      assert encoded == Encoder.encode_fnum(1051, wire_delimited()) <> <<3, 10, 20, 30>>
      assert Ext.Foo1.decode(encoded) == packed_msg

      # Schema-marked packed: true extension also accepts unpacked wire encoding
      unpacked_bin =
        Encoder.encode_fnum(1051, wire_varint()) <>
          <<10>> <>
          Encoder.encode_fnum(1051, wire_varint()) <>
          <<20>> <>
          Encoder.encode_fnum(1051, wire_varint()) <> <<30>>

      assert Ext.Foo1.decode(unpacked_bin) == packed_msg
    end

    test "packed repeated fixed32 and fixed64 extensions handle single and multiple elements" do
      # Single-element packed fixed32 (tag 1050)
      single_f32 = Encoder.encode_fnum(1050, wire_delimited()) <> <<4, 42::little-32>>
      msg = Ext.Foo1.decode(single_f32)
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :repeated_fixed32) == [42]
      assert Protobuf.get_unknown_fields(msg) == []

      # Multi-element packed fixed32 (tag 1050)
      multi_f32 =
        Encoder.encode_fnum(1050, wire_delimited()) <>
          <<12, 1::little-32, 2::little-32, 3::little-32>>

      msg = Ext.Foo1.decode(multi_f32)
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :repeated_fixed32) == [1, 2, 3]
      assert Protobuf.get_unknown_fields(msg) == []

      # Single-element packed fixed64 (tag 1052)
      single_f64 = Encoder.encode_fnum(1052, wire_delimited()) <> <<8, 42::little-64>>
      msg = Ext.Foo1.decode(single_f64)
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :repeated_fixed64) == [42]
      assert Protobuf.get_unknown_fields(msg) == []

      # Multi-element packed fixed64 (tag 1052)
      multi_f64 =
        Encoder.encode_fnum(1052, wire_delimited()) <>
          <<24, 10::little-64, 20::little-64, 30::little-64>>

      msg = Ext.Foo1.decode(multi_f64)
      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :repeated_fixed64) == [10, 20, 30]
      assert Protobuf.get_unknown_fields(msg) == []
    end

    test "empty packed repeated extension decodes cleanly without adding unknown fields" do
      empty_packed = Encoder.encode_fnum(1049, wire_delimited()) <> <<0>>
      msg = Ext.Foo1.decode(empty_packed)

      assert msg == %Ext.Foo1{}
      assert Protobuf.get_unknown_fields(msg) == []
    end

    test "truncated packed fixed32 or fixed64 extension raises DecodeError" do
      truncated_f32 = Encoder.encode_fnum(1050, wire_delimited()) <> <<5, 1, 0, 0, 0, 2>>

      assert_raise Protobuf.DecodeError, ~r{insufficient data decoding packed fixed32}, fn ->
        Ext.Foo1.decode(truncated_f32)
      end

      truncated_f64 = Encoder.encode_fnum(1052, wire_delimited()) <> <<3, 1, 0, 0>>

      assert_raise Protobuf.DecodeError, ~r{insufficient data decoding packed fixed64}, fn ->
        Ext.Foo1.decode(truncated_f64)
      end
    end

    test "mixed packed, unpacked, and mismatched occurrences on the same extension tag" do
      # tag 1049 (:foo2, repeated uint32):
      # unpacked 1, packed [2, 3], mismatched fixed32, empty packed, unpacked 4,
      # packed [5, 6], mismatched fixed64
      bin =
        Encoder.encode_fnum(1049, wire_varint()) <>
          <<1>> <>
          Encoder.encode_fnum(1049, wire_delimited()) <>
          <<2, 2, 3>> <>
          Encoder.encode_fnum(1049, wire_32bits()) <>
          <<1, 2, 3, 4>> <>
          Encoder.encode_fnum(1049, wire_delimited()) <>
          <<0>> <>
          Encoder.encode_fnum(1049, wire_varint()) <>
          <<4>> <>
          Encoder.encode_fnum(1049, wire_delimited()) <>
          <<2, 5, 6>> <>
          Encoder.encode_fnum(1049, wire_64bits()) <> <<1, 2, 3, 4, 5, 6, 7, 8>>

      msg = Ext.Foo1.decode(bin)

      assert Ext.Foo1.get_extension(msg, Ext.PbExtension, :foo2) == [1, 2, 3, 4, 5, 6]

      assert Protobuf.get_unknown_fields(msg) == [
               {1049, wire_32bits(), <<1, 2, 3, 4>>},
               {1049, wire_64bits(), <<1, 2, 3, 4, 5, 6, 7, 8>>}
             ]

      roundtripped = msg |> Ext.Foo1.encode() |> Ext.Foo1.decode()
      assert roundtripped == msg

      # tag 1050 (:repeated_fixed32):
      # unpacked 10, packed [20, 30], mismatched varint 99, unpacked 40
      f32_bin =
        Encoder.encode_fnum(1050, wire_32bits()) <>
          <<10::little-32>> <>
          Encoder.encode_fnum(1050, wire_delimited()) <>
          <<8, 20::little-32, 30::little-32>> <>
          Encoder.encode_fnum(1050, wire_varint()) <>
          <<99>> <>
          Encoder.encode_fnum(1050, wire_32bits()) <> <<40::little-32>>

      f32_msg = Ext.Foo1.decode(f32_bin)

      assert Ext.Foo1.get_extension(f32_msg, Ext.PbExtension, :repeated_fixed32) == [
               10,
               20,
               30,
               40
             ]

      assert Protobuf.get_unknown_fields(f32_msg) == [{1050, wire_varint(), 99}]

      roundtripped_f32 = f32_msg |> Ext.Foo1.encode() |> Ext.Foo1.decode()
      assert roundtripped_f32 == f32_msg
    end
  end
end
